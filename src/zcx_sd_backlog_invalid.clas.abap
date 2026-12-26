*&---------------------------------------------------------------------*
*& Class ZCX_SD_BACKLOG_INVALID
*&---------------------------------------------------------------------*
*& Invalid backlog request (no key date, key date in the future,
*& negative minimum amount). Caller error, not "empty backlog" -
*& an empty result is data and returns as an empty table; an
*& impossible request raises, same split as the delivery guard.
*&---------------------------------------------------------------------*
CLASS zcx_sd_backlog_invalid DEFINITION
  PUBLIC
  INHERITING FROM cx_static_check
  CREATE PUBLIC.

  PUBLIC SECTION.
    DATA mv_detail TYPE string READ-ONLY.

    METHODS constructor
      IMPORTING
        iv_detail TYPE string OPTIONAL
        previous  TYPE REF TO cx_root OPTIONAL.

ENDCLASS.


CLASS zcx_sd_backlog_invalid IMPLEMENTATION.

  METHOD constructor.
    super->constructor( previous = previous ).
    mv_detail = iv_detail.
  ENDMETHOD.

ENDCLASS.
