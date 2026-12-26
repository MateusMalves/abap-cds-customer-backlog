*&---------------------------------------------------------------------*
*& ABAP Unit tests for the pure part of ZCL_SD_BACKLOG_READER.
*& The CDS read itself needs a system (and a CDS test double to fake
*& the view); classify_age is pure, so its boundaries are proven
*& here without any table. Not executed in this environment - see
*& README, same honesty rule as the ABAP Unit step.
*&---------------------------------------------------------------------*
CLASS ltcl_classify_age DEFINITION FINAL FOR TESTING
  DURATION SHORT
  RISK LEVEL HARMLESS.

  PRIVATE SECTION.
    METHODS same_day_is_current FOR TESTING.
    METHODS day_30_is_current FOR TESTING.
    METHODS day_31_is_watch FOR TESTING.
    METHODS day_90_is_watch FOR TESTING.
    METHODS day_91_is_stale FOR TESTING.
    METHODS future_oldest_clamps_to_zero FOR TESTING.

    METHODS assert_bucket
      IMPORTING
        iv_oldest_date TYPE d
        iv_expected    TYPE string
        iv_expected_age TYPE i.
ENDCLASS.


CLASS ltcl_classify_age IMPLEMENTATION.

  METHOD assert_bucket.
    DATA(ls_age) = zcl_sd_backlog_reader=>classify_age(
      iv_key_date    = '20261226'
      iv_oldest_date = iv_oldest_date ).
    cl_abap_unit_assert=>assert_equals(
      act = ls_age-age_bucket
      exp = iv_expected
      msg = |oldest { iv_oldest_date } should bucket { iv_expected }| ).
    cl_abap_unit_assert=>assert_equals(
      act = ls_age-age_in_days
      exp = iv_expected_age
      msg = |oldest { iv_oldest_date } age mismatch| ).
  ENDMETHOD.

  METHOD same_day_is_current.
    assert_bucket( iv_oldest_date = '20261226'
                   iv_expected = 'CURRENT' iv_expected_age = 0 ).
  ENDMETHOD.

  METHOD day_30_is_current.
    assert_bucket( iv_oldest_date = '20261126'
                   iv_expected = 'CURRENT' iv_expected_age = 30 ).
  ENDMETHOD.

  METHOD day_31_is_watch.
    assert_bucket( iv_oldest_date = '20261125'
                   iv_expected = 'WATCH' iv_expected_age = 31 ).
  ENDMETHOD.

  METHOD day_90_is_watch.
    assert_bucket( iv_oldest_date = '20260927'
                   iv_expected = 'WATCH' iv_expected_age = 90 ).
  ENDMETHOD.

  METHOD day_91_is_stale.
    assert_bucket( iv_oldest_date = '20260926'
                   iv_expected = 'STALE' iv_expected_age = 91 ).
  ENDMETHOD.

  METHOD future_oldest_clamps_to_zero.
    assert_bucket( iv_oldest_date = '20270101'
                   iv_expected = 'CURRENT' iv_expected_age = 0 ).
  ENDMETHOD.

ENDCLASS.
