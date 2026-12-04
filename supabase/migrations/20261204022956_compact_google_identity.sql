DO $migration$
BEGIN
  PERFORM pg_advisory_xact_lock(1040354273);
  IF NOT EXISTS (SELECT 1 FROM pg_catalog.pg_class
    WHERE oid=to_regclass('antam.google_accounts') AND relkind='r') THEN
    RETURN;
  END IF;
  PERFORM set_config('lock_timeout','5s',true);
  LOCK TABLE antam.nguoi_dung, antam.google_accounts IN ACCESS EXCLUSIVE MODE;
  ALTER TABLE antam.nguoi_dung ADD COLUMN google_subject TEXT UNIQUE;
  UPDATE antam.nguoi_dung u SET google_subject=g.subject
    FROM antam.google_accounts g WHERE u.id=g.user_id;
  DROP TABLE antam.google_accounts;
END;
$migration$;

CREATE OR REPLACE VIEW antam.google_accounts WITH (security_invoker=true) AS
  SELECT google_subject AS subject,id AS user_id FROM antam.nguoi_dung WHERE google_subject IS NOT NULL;

CREATE OR REPLACE FUNCTION antam.write_google_account() RETURNS trigger
LANGUAGE plpgsql SET search_path='' AS $function$
BEGIN
  IF TG_OP='DELETE' THEN
    UPDATE antam.nguoi_dung SET google_subject=NULL WHERE id=OLD.user_id AND google_subject=OLD.subject;
    RETURN OLD;
  END IF;
  IF NEW.subject IS NULL OR NEW.user_id IS NULL THEN
    RAISE EXCEPTION 'Missing Google account subject or user' USING ERRCODE='23502';
  END IF;
  UPDATE antam.nguoi_dung SET google_subject=NEW.subject WHERE id=NEW.user_id AND google_subject IS NULL;
  IF FOUND OR EXISTS (SELECT 1 FROM antam.nguoi_dung WHERE id=NEW.user_id AND google_subject=NEW.subject) THEN
    RETURN NEW;
  END IF;
  RAISE EXCEPTION 'Google account cannot be linked to this user' USING ERRCODE='23505';
END;
$function$;
CREATE OR REPLACE TRIGGER google_account_write INSTEAD OF INSERT OR DELETE ON antam.google_accounts
  FOR EACH ROW EXECUTE FUNCTION antam.write_google_account();
REVOKE ALL ON antam.google_accounts FROM PUBLIC;
REVOKE ALL ON FUNCTION antam.write_google_account() FROM PUBLIC;
