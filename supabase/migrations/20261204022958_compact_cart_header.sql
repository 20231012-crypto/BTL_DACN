DO $migration$
BEGIN
  PERFORM pg_advisory_xact_lock(1040354273);
  IF NOT EXISTS (SELECT 1 FROM pg_catalog.pg_class
    WHERE oid=to_regclass('antam.gio_hang') AND relkind='r') THEN
    RETURN;
  END IF;
  PERFORM set_config('lock_timeout','5s',true);
  LOCK TABLE antam.nguoi_dung, antam.gio_hang, antam.chi_tiet_gio_hang,
    antam.chi_tiet_gio_hang_combo IN ACCESS EXCLUSIVE MODE;
  ALTER TABLE antam.nguoi_dung
    ADD COLUMN cart_id BIGINT UNIQUE,
    ADD COLUMN cart_updated_at TEXT,
    ADD CONSTRAINT user_cart_fields CHECK ((cart_id IS NULL)=(cart_updated_at IS NULL));
  CREATE SEQUENCE antam.user_cart_id_seq AS BIGINT OWNED BY antam.nguoi_dung.cart_id;
  PERFORM setval('antam.user_cart_id_seq',GREATEST(
    (SELECT last_value FROM antam.gio_hang_id_seq),
    (SELECT COALESCE(MAX(id),1) FROM antam.gio_hang)
  ));
  UPDATE antam.nguoi_dung u SET cart_id=g.id,cart_updated_at=g.updated_at
    FROM antam.gio_hang g WHERE u.id=g.user_id;
  ALTER TABLE antam.chi_tiet_gio_hang DROP CONSTRAINT chi_tiet_gio_hang_cart_id_fkey,
    ADD CONSTRAINT chi_tiet_gio_hang_cart_id_fkey FOREIGN KEY(cart_id)
      REFERENCES antam.nguoi_dung(cart_id) ON DELETE CASCADE DEFERRABLE INITIALLY IMMEDIATE;
  ALTER TABLE antam.chi_tiet_gio_hang_combo DROP CONSTRAINT chi_tiet_gio_hang_combo_cart_id_fkey,
    ADD CONSTRAINT chi_tiet_gio_hang_combo_cart_id_fkey FOREIGN KEY(cart_id)
      REFERENCES antam.nguoi_dung(cart_id) ON DELETE CASCADE DEFERRABLE INITIALLY IMMEDIATE;
  DROP TABLE antam.gio_hang;
END;
$migration$;

CREATE OR REPLACE VIEW antam.gio_hang WITH (security_invoker=true) AS
  SELECT cart_id AS id,id AS user_id,cart_updated_at AS updated_at FROM antam.nguoi_dung WHERE cart_id IS NOT NULL;
ALTER VIEW antam.gio_hang ALTER COLUMN id SET DEFAULT nextval('antam.user_cart_id_seq');
ALTER VIEW antam.gio_hang ALTER COLUMN updated_at SET DEFAULT to_char(now() AT TIME ZONE 'UTC','YYYY-MM-DD"T"HH24:MI:SS.MS"Z"');

CREATE OR REPLACE FUNCTION antam.write_cart_header() RETURNS trigger
LANGUAGE plpgsql SET search_path='' AS $function$
BEGIN
  IF TG_OP='DELETE' THEN
    DELETE FROM antam.chi_tiet_gio_hang WHERE cart_id=OLD.id;
    DELETE FROM antam.chi_tiet_gio_hang_combo WHERE cart_id=OLD.id;
    UPDATE antam.nguoi_dung SET cart_id=NULL,cart_updated_at=NULL WHERE id=OLD.user_id AND cart_id=OLD.id;
    RETURN OLD;
  END IF;
  IF NEW.id IS NULL OR NEW.updated_at IS NULL THEN
    RAISE EXCEPTION 'Missing cart ID or timestamp' USING ERRCODE='23502';
  END IF;
  UPDATE antam.nguoi_dung SET cart_id=NEW.id,cart_updated_at=NEW.updated_at WHERE id=NEW.user_id AND cart_id IS NULL;
  IF FOUND OR EXISTS (SELECT 1 FROM antam.nguoi_dung
    WHERE id=NEW.user_id AND cart_id=NEW.id AND cart_updated_at=NEW.updated_at) THEN
    RETURN NEW;
  END IF;
  RAISE EXCEPTION 'Cart owner is missing or already has a cart' USING ERRCODE='23505';
END;
$function$;
CREATE OR REPLACE TRIGGER cart_header_write INSTEAD OF INSERT OR DELETE ON antam.gio_hang
  FOR EACH ROW EXECUTE FUNCTION antam.write_cart_header();
REVOKE ALL ON antam.gio_hang FROM PUBLIC;
REVOKE ALL ON FUNCTION antam.write_cart_header() FROM PUBLIC;
