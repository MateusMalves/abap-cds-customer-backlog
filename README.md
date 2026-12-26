# ABAP CDS — Customer Backlog (SD)

Backlog de pedidos de venda em aberto por organização de vendas, cliente e moeda, modelado em **CDS views em camadas** (basic → interface → consumption) com associação, parâmetros, agregação empurrada para o HANA e anotações semânticas/UI — mais um leitor ABAP fino e um relatório ALV consumindo a view.

Projeto da trilha SAP ABAP — degrau **CDS view**, depois da base clássica (ALV/Open SQL, seleção validada, tabelas internas, OO, ABAP Unit). SAP em formação, engenharia sênior: a bagagem de quem já modela view e `GROUP BY` em SQL há anos aplicada ao vocabulário CDS/VDM, sem se vender como experiente em SAP.

## A pergunta que ele responde

> Para cada cliente, quanto pedido de venda está em aberto (não totalmente entregue, não rejeitado) numa data de corte — quantos pedidos, quantos itens, qual valor líquido, e desde quando o item mais antigo está esperando?

## Camadas (VDM)

| View | Camada | O que faz |
|---|---|---|
| `ZI_SD_Customer` (`zi_sd_customer.ddls.asddls`) | basic | `KNA1` com nomes de negócio, chave preservada, `@Analytics.dataCategory: #DIMENSION`. Sem join e sem filtro inventado: quem consome decide o que é "cliente ativo" |
| `ZI_SD_SalesOrderItem` (`zi_sd_sales_order_item.ddls.asddls`) | interface | `VBAK` ⋈ `VBAP`, **LEFT OUTER JOIN** em `VBUP` (item sem status continua em aberto — INNER JOIN faria ele sumir do backlog), **associação** `_Customer`, status virando booleano nomeado (`IsFullyDelivered`, `IsRejected`), `@Semantics.amount/quantity` amarrando valor↔moeda e quantidade↔unidade |
| `ZC_SD_CustomerBacklog` (`zc_sd_customer_backlog.ddls.asddls`) | consumption | **Parâmetros** `p_key_date` / `p_min_net_amount`, agregação no HANA (`SUM`, `COUNT(DISTINCT pedido)`, `COUNT(*)`, `MIN(data)`, `GROUP BY`, `HAVING`), moeda **na chave** (somar `NETWR` entre moedas é número sem significado), anotações `@UI.lineItem` e `@Analytics.dataCategory: #CUBE` |

Consumo em ABAP: `ZCL_SD_BACKLOG_READER` valida a requisição (data vazia/futura, mínimo negativo → `ZCX_SD_BACKLOG_INVALID`), passa os parâmetros para a view, lê **uma linha por cliente** e deriva a faixa de idade do pedido mais antigo (`CURRENT` ≤ 30d, `WATCH` 31–90d, `STALE` > 90d) num método puro com 6 testes ABAP Unit de fronteira. `ZSD_CUSTOMER_BACKLOG` é o relatório fino: tela de seleção → leitor → ALV. Nenhuma regra de backlog mora no relatório — a definição é o contrato da view, então relatório, OData e query analítica não divergem em três definições.

## Conceitos demonstrados

- **Code pushdown**: agregação no banco, não `SELECT` de itens + soma em tabela interna — o mesmo motivo de escrever o `GROUP BY` em SQL em vez de somar em loop no Python
- **Associação vs JOIN**: `_Customer` é um LEFT JOIN declarado e reutilizável que o otimizador só executa se o consumidor navegar — o `relationship()` do ORM, na camada de dados
- **Parâmetros de view** como contrato (`$parameters.p_key_date`), em vez de cada consumidor reinventar o `WHERE`
- **Anotações com consequência**: `@Semantics.amount.currencyCode` impede somar valor sem moeda; `@UI.lineItem` prepara a mesma view para Fiori/ALV anotado; `@AccessControl` declarado explicitamente (ver limitações)
- **LEFT JOIN consciente** em tabela de status e **flag nomeada** em vez de `LFSTA = 'C'` copiado em cinco relatórios
- **Moeda na chave do agrupamento** e `COUNT(DISTINCT)` para pedidos vs `COUNT(*)` para itens — os dois números que um `COUNT(*)` sozinho confundiria
- Leitor ABAP com validação antes do banco, `sy-subrc` tratado como backlog vazio legítimo, exceção própria para requisição impossível

## Estrutura

```
src/
  zi_sd_customer.ddls.asddls            " basic view (KNA1)
  zi_sd_sales_order_item.ddls.asddls    " interface view (VBAK/VBAP/VBUP + associação)
  zc_sd_customer_backlog.ddls.asddls    " consumption view (parâmetros + agregação)
  zcl_sd_backlog_reader.clas.abap       " leitor ABAP + classify_age puro
  zcl_sd_backlog_reader.clas.testclasses.abap  " 6 testes de fronteira
  zcx_sd_backlog_invalid.clas.abap      " exceção de requisição inválida
  zsd_customer_backlog.prog.abap        " relatório fino + ALV
EXPLICACAO.md                           " conceito a conceito, ancorado em SQL/Python
CHANGELOG.md
abaplint.json                           " lint estático
.github/workflows/abaplint.yml          " CI: abaplint a cada push/PR
```

Nomes de arquivo no padrão abapGit (`.ddls.asddls` para CDS), prontos para importar num sistema de prática.

## Validação — e o limite dela, dito plainamente

- Lint estático com [abaplint](https://abaplint.org): **0 issues** (local e na CI), 7 arquivos analisados, sintaxe ABAP 7.54.
- **Nada foi ativado nem executado num sistema SAP** (produtivo nem de prática): não há sistema ligado neste ambiente. CI verde aqui significa DDL/ABAP bem-formados e parseáveis, **não** view ativada nem teste verde. Os 6 testes ABAP Unit também não rodaram.
- Com um sistema de prática: importar via abapGit, ativar as três views na ordem (basic → interface → consumption), abrir a consumption no ADT (Data Preview pedindo os parâmetros) e rodar o relatório/testes.

## Limitações conhecidas

- `@AccessControl.authorizationCheck: #NOT_REQUIRED` nas três views: sem DCL, qualquer usuário com acesso à view vê todos os clientes. Num cliente real isso seria `#CHECK` + DCL por organização de vendas — declarado aqui em vez de fingir controle que não existe.
- A data de corte é **as-of por data de criação** (`ERDAT <= p_key_date`), não replay histórico de status: um pedido criado antes da data mas entregue depois dela aparece como aberto na foto de hoje, não como estava naquela data. Replay de verdade pediria histórico de status (ex.: tabelas de mudança), fora do escopo deste degrau.
- "Em aberto" = não totalmente entregue (`VBUP-LFSTA <> 'C'`) e não rejeitado (`ABGRU` vazio). Entrega parcial conta o valor cheio do item; ratear por quantidade entregue é refinamento de negócio, não escondido aqui.
- Tipos/campos são os standard de SD (`VBAK/VBAP/VBUP/KNA1`); divergência de release só apareceria na ativação.

> Honestidade de escopo: projeto de estudo da trilha SAP ABAP, de quem está estudando SAP ABAP/CDS/RAP (em formação, ainda sem trabalho em SAP) com experiência prévia longa em backend Python, banco de dados e DevOps/Cloud. Não executado em sistema SAP produtivo nem de prática.
