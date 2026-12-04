-- Run with the previous application stopped. The block is atomic, including the
-- backfill and drops. No CASCADE: an unexpected dependency aborts the upgrade.
DO $migration$
BEGIN
  PERFORM pg_advisory_xact_lock(1040354273);
  IF to_regclass('antam.khach_hang') IS NULL
     AND to_regclass('antam.nhan_vien') IS NULL
     AND to_regclass('antam.quan_tri_vien') IS NULL THEN
    RETURN;
  END IF;

  PERFORM set_config('lock_timeout', '5s', true);
  LOCK TABLE antam.nguoi_dung, antam.khach_hang, antam.nhan_vien,
    antam.quan_tri_vien IN ACCESS EXCLUSIVE MODE;

  ALTER TABLE antam.nguoi_dung
    ADD COLUMN customer_registered BIGINT NOT NULL DEFAULT 0
      CHECK (customer_registered IN (0, 1)),
    ADD COLUMN job_title TEXT CHECK (job_title IN ('pharmacist', 'sales', 'warehouse'));

  UPDATE antam.nguoi_dung AS u SET customer_registered = 1
    FROM antam.khach_hang AS k WHERE k.id = u.id;
  UPDATE antam.nguoi_dung AS u SET job_title = n.job_title
    FROM antam.nhan_vien AS n WHERE n.id = u.id;

  DROP TABLE antam.khach_hang, antam.nhan_vien, antam.quan_tri_vien;
END;
$migration$;
