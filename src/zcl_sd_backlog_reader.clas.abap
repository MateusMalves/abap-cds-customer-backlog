*&---------------------------------------------------------------------*
*& Class ZCL_SD_BACKLOG_READER
*&---------------------------------------------------------------------*
*& Thin ABAP consumer of the CDS consumption view
*& ZC_SD_CustomerBacklog. The heavy work (join, status flags,
*& SUM / COUNT DISTINCT / GROUP BY / HAVING) already happened in
*& HANA via code pushdown; this class only:
*&   1. validates the request before touching the database,
*&   2. passes the view parameters and reads one row per customer,
*&   3. derives the age bucket of the oldest open order - presentation
*&      logic that does not belong in the view, kept as a pure
*&      method so ABAP Unit can prove the boundaries.
*&
*& Python anchor: this is the repository/service layer calling a
*& parameterized SQL view; classify_age is the pure function you
*& would unit-test with pytest parametrize.
*&---------------------------------------------------------------------*
CLASS zcl_sd_backlog_reader DEFINITION
  PUBLIC
  FINAL
  CREATE PUBLIC.

  PUBLIC SECTION.
    TYPES: BEGIN OF ty_row,
             sales_organization     TYPE vkorg,
             customer               TYPE kunnr,
             transaction_currency   TYPE waerk,
             open_order_count       TYPE i,
             open_item_count        TYPE i,
             open_net_amount        TYPE netwr,
             oldest_open_order_date TYPE d,
             age_in_days            TYPE i,
             age_bucket             TYPE string,
           END OF ty_row,
           ty_rows TYPE STANDARD TABLE OF ty_row WITH EMPTY KEY.

    "! Read the backlog snapshot. Empty table = no open backlog for
    "! the filters (data, not an error). Impossible input raises.
    METHODS read
      IMPORTING
        iv_key_date           TYPE d
        iv_min_net_amount     TYPE netwr DEFAULT 0
        iv_sales_organization TYPE vkorg OPTIONAL
      RETURNING
        VALUE(rt_rows)        TYPE ty_rows
      RAISING
        zcx_sd_backlog_invalid.

    "! Pure: age in days of the oldest open order, bucketed for
    "! triage. Boundaries: <= 30 current, 31-90 watch, > 90 stale.
    "! A future oldest date (should not happen after validation)
    "! buckets as current with age clamped to 0, never negative.
    CLASS-METHODS classify_age
      IMPORTING
        iv_key_date    TYPE d
        iv_oldest_date TYPE d
      RETURNING
        VALUE(rs_age)  TYPE ty_row.

  PRIVATE SECTION.
    CLASS-METHODS validate
      IMPORTING
        iv_key_date       TYPE d
        iv_min_net_amount TYPE netwr
      RAISING
        zcx_sd_backlog_invalid.

ENDCLASS.


CLASS zcl_sd_backlog_reader IMPLEMENTATION.

  METHOD read.
    validate( iv_key_date       = iv_key_date
              iv_min_net_amount = iv_min_net_amount ).

    " Parameters go into the view contract, not into a WHERE the
    " caller re-invents: every consumer (this class, OData, an
    " analytical query) gets the same as-of/minimum semantics.
    " The sales-organization filter stays in WHERE because it is a
    " selection, not part of the backlog definition; empty means
    " all organizations.
    SELECT FROM zc_sd_customer_backlog(
             p_key_date       = @iv_key_date,
             p_min_net_amount = @iv_min_net_amount )
      FIELDS salesorganization   AS sales_organization,
             customer            AS customer,
             transactioncurrency AS transaction_currency,
             openordercount      AS open_order_count,
             openitemcount       AS open_item_count,
             opennetamount       AS open_net_amount,
             oldestopenorderdate AS oldest_open_order_date
      WHERE salesorganization = @iv_sales_organization
         OR @iv_sales_organization = ''
      ORDER BY opennetamount DESCENDING
      INTO CORRESPONDING FIELDS OF TABLE @rt_rows.

    " sy-subrc = 4 here is a legitimate empty backlog, not a failure:
    " rt_rows stays empty and the caller decides how to say so.
    LOOP AT rt_rows ASSIGNING FIELD-SYMBOL(<ls_row>).
      DATA(ls_age) = classify_age(
        iv_key_date    = iv_key_date
        iv_oldest_date = <ls_row>-oldest_open_order_date ).
      <ls_row>-age_in_days = ls_age-age_in_days.
      <ls_row>-age_bucket  = ls_age-age_bucket.
    ENDLOOP.
  ENDMETHOD.

  METHOD classify_age.
    rs_age-age_in_days = iv_key_date - iv_oldest_date.
    IF rs_age-age_in_days < 0.
      rs_age-age_in_days = 0.
    ENDIF.

    rs_age-age_bucket = COND string(
      WHEN rs_age-age_in_days <= 30 THEN 'CURRENT'
      WHEN rs_age-age_in_days <= 90 THEN 'WATCH'
      ELSE 'STALE' ).
  ENDMETHOD.

  METHOD validate.
    IF iv_key_date IS INITIAL.
      RAISE EXCEPTION TYPE zcx_sd_backlog_invalid
        EXPORTING
          iv_detail = 'Key date is initial'.
    ENDIF.

    IF iv_key_date > sy-datum.
      RAISE EXCEPTION TYPE zcx_sd_backlog_invalid
        EXPORTING
          iv_detail = 'Key date is in the future'.
    ENDIF.

    IF iv_min_net_amount < 0.
      RAISE EXCEPTION TYPE zcx_sd_backlog_invalid
        EXPORTING
          iv_detail = 'Minimum net amount is negative'.
    ENDIF.
  ENDMETHOD.

ENDCLASS.
