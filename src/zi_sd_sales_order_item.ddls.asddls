// ---------------------------------------------------------------------
// ZI_SD_SalesOrderItem - interface view: sales order item with header
// and delivery/invoice status, plus an association to the customer.
//
// Design decisions worth defending:
//  * LEFT OUTER JOIN to VBUP (item status): an item without a status
//    row is still an open item. An INNER JOIN would make it vanish
//    from every backlog number built on top of this view.
//  * Association instead of a JOIN to KNA1: the customer fields are
//    only read when a consumer actually navigates _Customer. In SQL
//    terms it is a declared, reusable LEFT JOIN the optimizer can
//    drop when unused - the ORM relationship() idea, in the database
//    layer instead of in Python.
//  * Status codes become named booleans (IsFullyDelivered) here, once.
//    Consumers filter on the business concept, not on LFSTA = 'C'
//    copied into five reports.
//  * Amount/quantity carry their currency/unit via @Semantics, so no
//    consumer can sum NETWR across currencies by accident without
//    the tooling complaining.
// ---------------------------------------------------------------------
@AbapCatalog.sqlViewName: 'ZVSDSOITEM'
@AbapCatalog.compiler.compareFilter: true
@AbapCatalog.preserveKey: true
@AccessControl.authorizationCheck: #NOT_REQUIRED
@EndUserText.label: 'SD sales order item (interface view)'
@Analytics.dataCategory: #FACT
define view ZI_SD_SalesOrderItem
  as select from vbak as Header
    inner join vbap as Item
      on Item.vbeln = Header.vbeln
    left outer join vbup as ItemStatus
      on  ItemStatus.vbeln = Item.vbeln
      and ItemStatus.posnr = Item.posnr
  association [1..1] to ZI_SD_Customer as _Customer
    on $projection.Customer = _Customer.Customer
{
  key Header.vbeln as SalesOrder,
  key Item.posnr   as SalesOrderItem,

      Header.auart as SalesOrderType,
      Header.vkorg as SalesOrganization,
      Header.vtweg as DistributionChannel,
      Header.spart as Division,
      Header.kunnr as Customer,
      Header.erdat as CreationDate,
      Item.matnr   as Material,
      Item.werks   as Plant,

      Header.waerk as TransactionCurrency,

      @Semantics.amount.currencyCode: 'TransactionCurrency'
      Item.netwr   as ItemNetAmount,

      Item.vrkme   as OrderQuantityUnit,

      @Semantics.quantity.unitOfMeasure: 'OrderQuantityUnit'
      Item.kwmeng  as OrderQuantity,

      // VBUP-LFSTA / FKSAA: 'C' = fully processed. Anything else
      // (including no VBUP row at all) means not fully delivered /
      // not fully invoiced.
      case
        when ItemStatus.lfsta = 'C' then 'X'
        else ''
      end as IsFullyDelivered,

      case
        when ItemStatus.fksaa = 'C' then 'X'
        else ''
      end as IsFullyInvoiced,

      // Rejected items (ABGRU filled) are not backlog. Exposed as a
      // flag instead of filtered here, same reasoning as above:
      // the interface view describes, the consumption view decides.
      case
        when Item.abgru <> '' then 'X'
        else ''
      end as IsRejected,

      _Customer
}
where
  // VBTYP 'C' = sales order. Quotations/inquiries ('B'/'A') are not
  // backlog and would inflate every number downstream.
  Header.vbtyp = 'C'
