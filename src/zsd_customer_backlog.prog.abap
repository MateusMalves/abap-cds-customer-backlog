*&---------------------------------------------------------------------*
*& Report ZSD_CUSTOMER_BACKLOG
*&---------------------------------------------------------------------*
*& Thin report over ZCL_SD_BACKLOG_READER / ZC_SD_CustomerBacklog:
*& selection screen in, ALV out. No backlog rule lives here - the
*& definition (open = not fully delivered, not rejected, as of the
*& key date, minimum amount) is the CDS view contract, so this
*& report, an OData service and an analytical query cannot drift
*& into three different definitions of "backlog".
*&---------------------------------------------------------------------*
REPORT zsd_customer_backlog.

SELECTION-SCREEN BEGIN OF BLOCK b1 WITH FRAME TITLE TEXT-001.
  PARAMETERS p_vkorg TYPE vkorg.
  PARAMETERS p_keydt TYPE d DEFAULT sy-datum OBLIGATORY.
  PARAMETERS p_min   TYPE netwr DEFAULT 0.
SELECTION-SCREEN END OF BLOCK b1.

START-OF-SELECTION.
  PERFORM run.

FORM run.
  DATA(lo_reader) = NEW zcl_sd_backlog_reader( ).

  TRY.
      DATA(lt_rows) = lo_reader->read(
        iv_key_date           = p_keydt
        iv_min_net_amount     = p_min
        iv_sales_organization = p_vkorg ).
    CATCH zcx_sd_backlog_invalid INTO DATA(lx_invalid).
      MESSAGE lx_invalid->mv_detail TYPE 'E'.
      RETURN.
  ENDTRY.

  IF lt_rows IS INITIAL.
    MESSAGE 'No open backlog for the informed filters' TYPE 'S'.
    RETURN.
  ENDIF.

  TRY.
      cl_salv_table=>factory(
        IMPORTING
          r_salv_table = DATA(lo_alv)
        CHANGING
          t_table      = lt_rows ).
      lo_alv->get_functions( )->set_all( abap_true ).
      lo_alv->display( ).
    CATCH cx_salv_msg INTO DATA(lx_salv).
      MESSAGE lx_salv->get_text( ) TYPE 'E'.
  ENDTRY.
ENDFORM.
