# Changelog

## 0.1.0 — 2026-12-26

- Degrau CDS da trilha SAP ABAP: backlog de pedidos de venda em aberto por cliente.
- Views em camadas VDM: `ZI_SD_Customer` (basic), `ZI_SD_SalesOrderItem` (interface, associação `_Customer`, LEFT JOIN em `VBUP`), `ZC_SD_CustomerBacklog` (consumption, parâmetros de data de corte/valor mínimo, agregação com moeda na chave).
- Leitor ABAP `ZCL_SD_BACKLOG_READER` com validação, exceção `ZCX_SD_BACKLOG_INVALID`, faixa de idade pura e 6 testes ABAP Unit de fronteira; relatório fino `ZSD_CUSTOMER_BACKLOG` com ALV.
- abaplint 0 issues local e na CI; nada ativado/executado em sistema SAP (sem sistema de prática ligado).
