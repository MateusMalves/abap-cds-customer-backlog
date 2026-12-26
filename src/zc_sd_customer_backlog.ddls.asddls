// ---------------------------------------------------------------------
// ZC_SD_CustomerBacklog - consumption view: open (not fully delivered,
// not rejected) sales order backlog per sales organization, customer
// and currency, as of a key date.
//
// This is the code-pushdown argument in one file: the aggregation
// (SUM / COUNT DISTINCT / MIN / GROUP BY / HAVING) runs in HANA next
// to the data. The ABAP consumer receives one row per customer
// instead of every open item to add up in an internal table - the
// same reason a senior Python dev writes the GROUP BY in SQL instead
// of fetching rows and summing in a loop.
//
// Parameters instead of hard-coded filters: the key date and the
// minimum amount are part of the view contract, so ABAP, an OData
// service or an analytical query all pass them the same way. SQL
// anchor: a table-valued function / parameterized view.
//
// Currency is part of the key on purpose: summing NETWR across
// currencies produces a number that means nothing. Grouping by
// TransactionCurrency makes that mistake structurally impossible.
// ---------------------------------------------------------------------
@AbapCatalog.sqlViewName: 'ZVSDCUSTBACKLOG'
@AbapCatalog.compiler.compareFilter: true
@AbapCatalog.preserveKey: true
@AccessControl.authorizationCheck: #NOT_REQUIRED
@EndUserText.label: 'SD customer backlog (consumption view)'
@Analytics.dataCategory: #CUBE
@UI.headerInfo: { typeName: 'Customer backlog',
                  typeNamePlural: 'Customer backlogs',
                  title: { value: 'Customer' } }
define view ZC_SD_CustomerBacklog
  with parameters
    p_key_date       : abap.dats,
    p_min_net_amount : abap.curr( 15, 2 )
  as select from ZI_SD_SalesOrderItem as Item
  association [1..1] to ZI_SD_Customer as _Customer
    on $projection.Customer = _Customer.Customer
{
  key Item.SalesOrganization as SalesOrganization,
  key Item.Customer          as Customer,
  key Item.TransactionCurrency as TransactionCurrency,

      @UI.lineItem: [{ position: 10, label: 'Open orders' }]
      count( distinct Item.SalesOrder ) as OpenOrderCount,

      @UI.lineItem: [{ position: 20, label: 'Open items' }]
      count( * ) as OpenItemCount,

      @UI.lineItem: [{ position: 30, label: 'Open net amount' }]
      @Semantics.amount.currencyCode: 'TransactionCurrency'
      sum( Item.ItemNetAmount ) as OpenNetAmount,

      @UI.lineItem: [{ position: 40, label: 'Oldest open order' }]
      min( Item.CreationDate ) as OldestOpenOrderDate,

      _Customer
}
where
      Item.IsFullyDelivered = ''
  and Item.IsRejected       = ''
  // As-of semantics: orders created after the key date do not exist
  // yet for this snapshot. Note the honest limit in the README: this
  // is creation-date as-of, not a full historical status replay.
  and Item.CreationDate <= $parameters.p_key_date
group by
  Item.SalesOrganization,
  Item.Customer,
  Item.TransactionCurrency
having
  sum( Item.ItemNetAmount ) >= $parameters.p_min_net_amount
