# EXPLICACAO — CDS view (degrau 5): backlog de cliente

Roteiro para replicar sozinho, conceito a conceito, ancorado no SQL/Python que você já domina. Ordem de leitura = ordem de criação: basic → interface → consumption → leitor ABAP → relatório. Sem sistema SAP ligado, a replicação aqui é ler/escrever o DDL e conferir com abaplint; a ativação fica para quando houver sistema de prática.

## 1. O mapa mental: CDS é a view SQL que você já escreve, com contrato

Em SQL você faria:

```sql
CREATE VIEW customer_backlog AS
SELECT h.vkorg, h.kunnr, h.waerk,
       COUNT(DISTINCT h.vbeln) AS open_orders,
       COUNT(*)                AS open_items,
       SUM(i.netwr)            AS open_net_amount,
       MIN(h.erdat)            AS oldest_open_order_date
FROM vbak h
JOIN vbap i  ON i.vbeln = h.vbeln
LEFT JOIN vbup s ON s.vbeln = i.vbeln AND s.posnr = i.posnr
WHERE h.vbtyp = 'C' AND COALESCE(s.lfsta, '') <> 'C' AND i.abgru = ''
GROUP BY h.vkorg, h.kunnr, h.waerk
HAVING SUM(i.netwr) >= :min_amount;
```

A CDS deste projeto é **essa mesma consulta**, fatiada em três views com anotações. O que CDS adiciona sobre a view SQL crua:

- **Anotações** (`@Semantics`, `@UI`, `@Analytics`): metadado que Fiori, ALV anotado e ferramentas analíticas leem da mesma definição. Na view SQL, esse conhecimento moraria em cada consumidor.
- **Associações**: relacionamentos declarados uma vez e navegáveis (`_Customer.CustomerName`), em vez de cada query repetir o JOIN.
- **Parâmetros tipados** no contrato da view, em vez de bind solto.
- **Um artefato só** para ABAP, OData e analytics — a definição de "backlog" não diverge entre relatório e serviço.

## 2. Camadas VDM: por que três views e não uma

É o mesmo instinto de separar `models` / `repository` / `service` no Python:

- **Basic** (`ZI_SD_Customer`): uma tabela, nomes de negócio, chave preservada. Nenhum filtro de negócio aqui. Se a basic filtrasse "cliente ativo", todo consumidor herdaria essa decisão sem poder desfazer.
- **Interface** (`ZI_SD_SalesOrderItem`): joins e semântica reutilizável (status vira `IsFullyDelivered`), associação para o cliente. Descreve o item; não decide o que é backlog.
- **Consumption** (`ZC_SD_CustomerBacklog`): uma pergunta específica, com parâmetros, agregação e anotações de UI. É a única camada que "decide" (aberto = não entregue + não rejeitado + até a data de corte + acima do mínimo).

Prefixos: `ZI_` = interface/basic, `ZC_` = consumption. É convenção VDM da SAP, não sintaxe — mas recrutador SAP lê o prefixo e já sabe a camada.

## 3. Basic view, linha a linha

```abap
@AbapCatalog.sqlViewName: 'ZVSDCUSTOMER'   " nome da view SQL gerada (máx. 16)
@AbapCatalog.preserveKey: true             " chave do DDIC vira chave da CDS
@AccessControl.authorizationCheck: #NOT_REQUIRED
@Analytics.dataCategory: #DIMENSION        " cliente é dimensão, não fato
define view ZI_SD_Customer as select from kna1 {
  key kunnr as Customer,
      name1 as CustomerName,
      ...
      loevm as DeletionFlag
}
```

- `key` marca o elemento-chave; `preserveKey` faz a chave da tabela ser a chave da view.
- `DeletionFlag` exposta de propósito: esconder aqui decidiria por todos os consumidores. Pedido aberto de cliente marcado para exclusão é justamente a linha que alguém precisa ver.
- `#NOT_REQUIRED` = sem controle de acesso (DCL). Honesto no README: em cliente real seria `#CHECK` + DCL por organização de vendas. Nunca deixe o default implícito fingindo que há controle.

## 4. Interface view: LEFT JOIN, associação, flag nomeada

Três decisões para saber defender em entrevista:

**LEFT OUTER JOIN em `VBUP`.** `VBUP` guarda status do item. Item recém-criado pode não ter linha de status ainda. Com INNER JOIN ele **some** do backlog; com LEFT JOIN ele aparece com status vazio = não entregue = aberto. Em SQL você já fez isso com tabela de status/flag opcional; aqui o custo do erro é número de backlog errado silenciosamente.

**Associação em vez de JOIN para `KNA1`:**

```abap
association [1..1] to ZI_SD_Customer as _Customer
  on $projection.Customer = _Customer.Customer
...
_Customer   " exposta na lista de elementos
```

- `[1..1]` = cardinalidade: cada item tem exatamente um cliente.
- `$projection.Customer` = "o elemento Customer desta view" (ainda não é coluna de tabela, é projeção).
- O JOIN só executa se o consumidor navegar (`_Customer.CustomerName` num SELECT, ou expandir no OData). É o `relationship()` do SQLAlchemy: declarado uma vez, carregado sob demanda — só que resolvido no banco, não no ORM.

**Flag nomeada em vez de código mágico:**

```abap
case when ItemStatus.lfsta = 'C' then 'X' else '' end as IsFullyDelivered
```

`LFSTA = 'C'` copiado em cinco relatórios é como `status == 3` espalhado pelo Python. A interface view traduz uma vez; consumidores filtram `IsFullyDelivered = ''`. Repare: sem linha no `VBUP`, `lfsta` é nulo/vazio, cai no `else` = não entregue. Correto pela construção.

**`@Semantics.amount.currencyCode: 'TransactionCurrency'`** amarra `ItemNetAmount` à moeda. Sem isso, nada impede somar BRL com USD. Com isso, a ferramenta analítica sabe que valor sem moeda não se soma — e na consumption a moeda entra na chave do `GROUP BY`, tornando o erro estruturalmente impossível. Quantidade idem: `@Semantics.quantity.unitOfMeasure`.

**`where Header.vbtyp = 'C'`**: `VBTYP` é a categoria do documento; `'C'` = pedido de venda. Cotação (`'B'`) não é backlog. Esse filtro mora na interface porque é definição do objeto ("item de pedido de venda"), não da pergunta.

## 5. Consumption view: parâmetros e pushdown

```abap
define view ZC_SD_CustomerBacklog
  with parameters
    p_key_date       : abap.dats,
    p_min_net_amount : abap.curr( 15, 2 )
  as select from ZI_SD_SalesOrderItem as Item
  ...
where Item.IsFullyDelivered = ''
  and Item.IsRejected = ''
  and Item.CreationDate <= $parameters.p_key_date
group by Item.SalesOrganization, Item.Customer, Item.TransactionCurrency
having sum( Item.ItemNetAmount ) >= $parameters.p_min_net_amount
```

- **Parâmetro é contrato**: quem consome é obrigado a informar data de corte e mínimo. Comparação: função table-valued / view parametrizada em SQL; no Python, a assinatura da função do repository em vez de global.
- **`$parameters.`** é como o corpo da view referencia o parâmetro.
- **Pushdown**: `SUM`/`COUNT DISTINCT`/`MIN`/`GROUP BY`/`HAVING` rodam no HANA, ao lado dos dados. O ABAP recebe uma linha por cliente. Alternativa ruim (que você já viu em código legado): `SELECT` de todos os itens abertos + `COLLECT` em tabela interna — o degrau 2 mostrou a ferramenta, este degrau mostra quando **não** usá-la.
- **`COUNT(DISTINCT SalesOrder)` vs `COUNT(*)`**: pedidos vs itens. Só `COUNT(*)` chamaria item de pedido — erro clássico de relatório de backlog.
- **Moeda na chave**: agrupar sem moeda somaria moedas diferentes num número só.
- **Limite honesto do as-of**: `CreationDate <= p_key_date` é foto por data de criação, não replay de status. Pedido criado antes da data e entregue depois aparece aberto. Está no README como limitação, não escondido.

Anotações de consumo: `@Analytics.dataCategory: #CUBE` (view agregável para analytics), `@UI.lineItem` com posição/label (a mesma view alimenta Fiori list report e ALV anotado), `@UI.headerInfo`. Anotação errada não quebra o SELECT — quebra a tela que confia nela. Por isso poucas e certas, em vez de enfeitar.

## 6. Leitor ABAP: consumir CDS com parâmetros

```abap
SELECT FROM zc_sd_customer_backlog(
         p_key_date       = @iv_key_date,
         p_min_net_amount = @iv_min_net_amount )
  FIELDS salesorganization AS sales_organization, ...
  WHERE salesorganization = @iv_sales_organization
     OR @iv_sales_organization = ''
  ORDER BY opennetamount DESCENDING
  INTO CORRESPONDING FIELDS OF TABLE @rt_rows.
```

- Parâmetros da view vão entre parênteses logo após o nome; `@` escapa variável ABAP (host variable), igual ao Open SQL que você já usa.
- Nomes de elemento CDS no SELECT são case-insensitive (`salesorganization`); `AS` renomeia para casar com o tipo ABAP no `INTO CORRESPONDING`.
- Filtro de organização fica no `WHERE` porque é **seleção**, não definição de backlog. Vazio = todas.
- `sy-subrc = 4` = backlog vazio legítimo, não erro: retorna tabela vazia. Requisição impossível (data futura, mínimo negativo) é outra coisa: exceção `ZCX_SD_BACKLOG_INVALID` **antes** de tocar o banco — validação de request, como no degrau 1.
- `classify_age` é método puro (data de corte + data mais antiga → idade/faixa), com clamp em 0 para data futura. Puro = testável sem banco: os 6 testes cobrem as fronteiras 30/31 e 90/91, o par que separa `<=` de `<` — mesmo raciocínio do degrau ABAP Unit. Idade/faixa é apresentação/triagem, por isso fica no ABAP e não na view: a view entrega o fato (`OldestOpenOrderDate`), o consumidor decide a faixa.

## 7. Relatório fino

`ZSD_CUSTOMER_BACKLOG`: `PARAMETERS` (organização opcional, data de corte obrigatória com default hoje, mínimo default 0) → leitor → `CL_SALV_TABLE`. Se a regra estivesse aqui, OData e analytics teriam que copiá-la. Relatório fino é o padrão dos degraus anteriores aplicado de novo: borda lê/mostra, regra mora num lugar só — agora esse lugar é a view.

## 8. Roteiro de replicação (sem sistema)

1. Escreva a consulta SQL equivalente (seção 1) de cabeça. Se ela está clara, a CDS é tradução.
2. Crie `zi_sd_customer.ddls.asddls` e rode `npx @abaplint/cli` — 0 issues antes de seguir.
3. Interface view: primeiro só `VBAK ⋈ VBAP`; depois LEFT JOIN `VBUP` + flags; por último a associação. Lint a cada passo.
4. Consumption: sem parâmetros primeiro (agregação pura), depois adicione parâmetros e `HAVING`. Confira: moeda está na chave? `COUNT(DISTINCT)` é pedido, `COUNT(*)` é item?
5. Leitor ABAP + exceção + `classify_age`; testes de fronteira escritos **antes** de ajustar os limites 30/90 (é o teste que prova o `<=`).
6. Relatório fino por último. Se você precisou escrever regra nele, a camada errada recebeu a regra.

Com sistema de prática: importar via abapGit, ativar basic → interface → consumption, Data Preview na consumption informando parâmetros, rodar relatório e ABAP Unit (`Ctrl+Shift+F10`).

## 9. Perguntas que isso te prepara para responder

- "CDS ou SELECT no ABAP?" → Pushdown e reuso: agregação/filtro no HANA, uma definição para ABAP/OData/analytics; ABAP fica com orquestração e apresentação.
- "Associação ou JOIN?" → Associação declara o relacionamento e só materializa quando navegada; JOIN força sempre. Cardinalidade errada na associação é bug de modelagem, não detalhe.
- "Onde fica o controle de acesso?" → DCL + `@AccessControl.authorizationCheck: #CHECK`. Aqui está `#NOT_REQUIRED` declarado e documentado como limitação de estudo.
- "E RAP?" → RAP consome CDS como modelo de dados (behavior por cima). Por isso CDS vem antes na escada: sem view bem modelada, RAP vira CRUD sobre tabela crua.
