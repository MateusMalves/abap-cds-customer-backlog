// ---------------------------------------------------------------------
// ZI_SD_Customer - basic/interface CDS view over KNA1.
//
// VDM layering (the part that matters in an interview):
//   basic view     -> one table, renamed to business language, key kept
//   interface view -> joins/associations, reusable semantics
//   consumption    -> aggregation + UI/analytics annotations for one use
// This is the basic layer: no join, no filter invented here. Whoever
// consumes it decides what "active customer" means; the view only
// gives the fields stable names.
//
// SQL anchor: CREATE VIEW zi_sd_customer AS SELECT kunnr AS customer,
// ... FROM kna1. The difference is everything around it: annotations,
// associations and the fact that ABAP, OData and analytics all read
// the same definition instead of each writing their own SELECT.
// ---------------------------------------------------------------------
@AbapCatalog.sqlViewName: 'ZVSDCUSTOMER'
@AbapCatalog.compiler.compareFilter: true
@AbapCatalog.preserveKey: true
@AccessControl.authorizationCheck: #NOT_REQUIRED
@EndUserText.label: 'SD customer (basic view)'
@Analytics.dataCategory: #DIMENSION
@ObjectModel.representativeKey: 'Customer'
define view ZI_SD_Customer
  as select from kna1
{
  key kunnr as Customer,

      @EndUserText.label: 'Customer name'
      name1 as CustomerName,

      land1 as Country,
      regio as Region,
      ort01 as City,

      // Deletion flag stays visible on purpose: hiding it here would
      // silently decide for every consumer. The backlog view does not
      // filter on it either - an open order for a customer marked for
      // deletion is exactly the row someone needs to see.
      loevm as DeletionFlag
}
