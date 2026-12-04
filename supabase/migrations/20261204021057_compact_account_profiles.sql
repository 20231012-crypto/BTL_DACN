-- Run with the previous application stopped. The block is atomic, including the
-- backfill and drops. No CASCADE: an unexpected dependency aborts the upgrade.
DO $migration$
BEGIN
  PERFORM pg_advisory_xact_lock(1040354273);
  IF NOT EXISTS (SELECT 1 FROM pg_catalog.pg_class
    WHERE oid=to_regclass('antam.nhan_vien') AND relkind IN ('r','p')) THEN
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

-- Legacy releases can read and write the merged profiles during deploy or rollback.
CREATE OR REPLACE VIEW antam.khach_hang WITH (security_invoker=true) AS
  SELECT id FROM antam.nguoi_dung WHERE customer_registered=1;
CREATE OR REPLACE VIEW antam.nhan_vien WITH (security_invoker=true) AS
  SELECT id,job_title FROM antam.nguoi_dung WHERE job_title IS NOT NULL;
CREATE OR REPLACE VIEW antam.quan_tri_vien WITH (security_invoker=true) AS
  SELECT uv.user_id AS id FROM antam.nguoi_dung_vai_tro uv
  JOIN antam.vai_tro v ON v.id=uv.role_id WHERE v.name='admin';

CREATE OR REPLACE FUNCTION antam.write_account_profile() RETURNS trigger
LANGUAGE plpgsql SET search_path='' AS $function$
BEGIN
  IF TG_TABLE_NAME='quan_tri_vien' THEN
    -- Admin membership is written separately through the actual role table.
    IF TG_OP='DELETE' THEN RETURN OLD; END IF;
    RETURN NEW;
  END IF;
  IF TG_OP='DELETE' THEN
    IF TG_TABLE_NAME='khach_hang' THEN
      UPDATE antam.nguoi_dung SET customer_registered=0 WHERE id=OLD.id;
    ELSE
      UPDATE antam.nguoi_dung SET job_title=NULL WHERE id=OLD.id;
    END IF;
    RETURN OLD;
  END IF;
  IF TG_TABLE_NAME='khach_hang' THEN
    UPDATE antam.nguoi_dung SET customer_registered=1 WHERE id=NEW.id AND customer_registered=0;
  ELSIF TG_OP='INSERT' THEN
    NEW.job_title := COALESCE(NEW.job_title,'sales');
    UPDATE antam.nguoi_dung SET job_title=NEW.job_title WHERE id=NEW.id AND job_title IS NULL;
  ELSE
    UPDATE antam.nguoi_dung SET job_title=NEW.job_title WHERE id=OLD.id;
  END IF;
  IF NOT FOUND THEN RETURN NULL; END IF;
  RETURN NEW;
END;
$function$;
CREATE OR REPLACE TRIGGER account_profile_write INSTEAD OF INSERT OR UPDATE OR DELETE ON antam.khach_hang
  FOR EACH ROW EXECUTE FUNCTION antam.write_account_profile();
CREATE OR REPLACE TRIGGER account_profile_write INSTEAD OF INSERT OR UPDATE OR DELETE ON antam.nhan_vien
  FOR EACH ROW EXECUTE FUNCTION antam.write_account_profile();
CREATE OR REPLACE TRIGGER account_profile_write INSTEAD OF INSERT OR DELETE ON antam.quan_tri_vien
  FOR EACH ROW EXECUTE FUNCTION antam.write_account_profile();
REVOKE ALL ON antam.khach_hang,antam.nhan_vien,antam.quan_tri_vien FROM PUBLIC;
REVOKE ALL ON FUNCTION antam.write_account_profile() FROM PUBLIC;
