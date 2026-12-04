DO $migration$
BEGIN
  PERFORM pg_advisory_xact_lock(1040354273);
  IF NOT EXISTS (SELECT 1 FROM pg_catalog.pg_class
    WHERE oid=to_regclass('antam.hang_tra_ve') AND relkind='r') THEN
    RETURN;
  END IF;
  PERFORM set_config('lock_timeout','5s',true);
  LOCK TABLE antam.yeu_cau_huy_hoan,antam.hang_tra_ve IN ACCESS EXCLUSIVE MODE;
  IF EXISTS (SELECT 1 FROM antam.hang_tra_ve g JOIN antam.yeu_cau_huy_hoan r ON r.id=g.request_id
    WHERE r.type<>'return' OR r.order_id<>g.order_id) THEN
    RAISE EXCEPTION 'Return tracking does not match its order request';
  END IF;
  -- Keep the old request projection unchanged, including SELECT * in older APIs.
  ALTER TABLE antam.yeu_cau_huy_hoan RENAME TO yeu_cau_don_hang;
  ALTER TABLE antam.yeu_cau_don_hang
    ADD COLUMN return_id BIGINT UNIQUE,
    ADD COLUMN return_status TEXT CHECK (return_status IN ('awaiting','in_transit','received','restocked','discarded')),
    ADD COLUMN return_carrier TEXT,
    ADD COLUMN return_tracking_code TEXT,
    ADD COLUMN return_note TEXT,
    ADD COLUMN return_handler_id BIGINT REFERENCES antam.nguoi_dung(id) DEFERRABLE INITIALLY IMMEDIATE,
    ADD COLUMN return_received_at TEXT,
    ADD COLUMN return_inspected_at TEXT,
    ADD COLUMN return_created_at TEXT,
    ADD COLUMN return_updated_at TEXT,
    ADD CONSTRAINT request_return_fields CHECK (
      (return_id IS NULL AND return_status IS NULL AND return_created_at IS NULL)
      OR (return_id IS NOT NULL AND type='return' AND return_status IS NOT NULL
        AND return_carrier IS NOT NULL AND return_tracking_code IS NOT NULL
        AND return_note IS NOT NULL AND return_created_at IS NOT NULL)
    );
  CREATE SEQUENCE antam.request_return_id_seq AS BIGINT OWNED BY antam.yeu_cau_don_hang.return_id;
  PERFORM setval('antam.request_return_id_seq',GREATEST(
    (SELECT last_value FROM antam.hang_tra_ve_id_seq),
    (SELECT COALESCE(MAX(id),1) FROM antam.hang_tra_ve)
  ));
  UPDATE antam.yeu_cau_don_hang r SET
    return_id=g.id,return_status=g.status,return_carrier=g.carrier,
    return_tracking_code=g.tracking_code,return_note=g.note,return_handler_id=g.handler_id,
    return_received_at=g.received_at,return_inspected_at=g.inspected_at,
    return_created_at=g.created_at,return_updated_at=g.updated_at
    FROM antam.hang_tra_ve g WHERE r.id=g.request_id;
  DROP TABLE antam.hang_tra_ve;
  CREATE INDEX idx_request_return_status ON antam.yeu_cau_don_hang(return_status,return_id) WHERE return_id IS NOT NULL;
END;
$migration$;

CREATE OR REPLACE VIEW antam.yeu_cau_huy_hoan WITH (security_invoker=true) AS
  SELECT id,order_id,user_id,type,reason,status,reply,refund_amount,restock,
    evidence_storage_name,evidence_mime_type,handler_id,created_at,updated_at
  FROM antam.yeu_cau_don_hang;
CREATE OR REPLACE VIEW antam.hang_tra_ve WITH (security_invoker=true) AS
  SELECT return_id AS id,id AS request_id,order_id,return_status AS status,return_carrier AS carrier,
    return_tracking_code AS tracking_code,return_note AS note,return_handler_id AS handler_id,
    return_received_at AS received_at,return_inspected_at AS inspected_at,
    return_created_at AS created_at,return_updated_at AS updated_at
  FROM antam.yeu_cau_don_hang WHERE return_id IS NOT NULL;
ALTER VIEW antam.hang_tra_ve ALTER COLUMN id SET DEFAULT nextval('antam.request_return_id_seq');
ALTER VIEW antam.hang_tra_ve ALTER COLUMN status SET DEFAULT 'awaiting';
ALTER VIEW antam.hang_tra_ve ALTER COLUMN carrier SET DEFAULT '';
ALTER VIEW antam.hang_tra_ve ALTER COLUMN tracking_code SET DEFAULT '';
ALTER VIEW antam.hang_tra_ve ALTER COLUMN note SET DEFAULT '';
ALTER VIEW antam.hang_tra_ve ALTER COLUMN created_at SET DEFAULT to_char(now() AT TIME ZONE 'UTC','YYYY-MM-DD"T"HH24:MI:SS.MS"Z"');

CREATE OR REPLACE FUNCTION antam.write_return_tracking() RETURNS trigger
LANGUAGE plpgsql SET search_path='' AS $function$
BEGIN
  IF TG_OP='DELETE' THEN
    UPDATE antam.yeu_cau_don_hang SET
      return_id=NULL,return_status=NULL,return_carrier=NULL,return_tracking_code=NULL,
      return_note=NULL,return_handler_id=NULL,return_received_at=NULL,return_inspected_at=NULL,
      return_created_at=NULL,return_updated_at=NULL
      WHERE id=OLD.request_id AND return_id=OLD.id;
    RETURN OLD;
  END IF;
  IF NEW.id IS NULL THEN
    RAISE EXCEPTION 'Missing return ID' USING ERRCODE='23502';
  END IF;
  UPDATE antam.yeu_cau_don_hang SET
    return_id=NEW.id,return_status=NEW.status,return_carrier=NEW.carrier,
    return_tracking_code=NEW.tracking_code,return_note=NEW.note,return_handler_id=NEW.handler_id,
    return_received_at=NEW.received_at,return_inspected_at=NEW.inspected_at,
    return_created_at=NEW.created_at,return_updated_at=NEW.updated_at
    WHERE id=NEW.request_id AND order_id=NEW.order_id AND type='return' AND return_id IS NULL;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Return already exists or does not match its order request' USING ERRCODE='23514';
  END IF;
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION antam.delete_order_request() RETURNS trigger
LANGUAGE plpgsql SET search_path='' AS $function$
BEGIN
  DELETE FROM antam.yeu_cau_don_hang WHERE id=OLD.id AND return_id IS NULL;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Order request still has return tracking' USING ERRCODE='23503';
  END IF;
  RETURN OLD;
END;
$function$;
CREATE OR REPLACE TRIGGER return_tracking_write INSTEAD OF INSERT OR DELETE ON antam.hang_tra_ve
  FOR EACH ROW EXECUTE FUNCTION antam.write_return_tracking();
CREATE OR REPLACE TRIGGER order_request_delete INSTEAD OF DELETE ON antam.yeu_cau_huy_hoan
  FOR EACH ROW EXECUTE FUNCTION antam.delete_order_request();
REVOKE ALL ON antam.hang_tra_ve,antam.yeu_cau_huy_hoan FROM PUBLIC;
REVOKE ALL ON FUNCTION antam.write_return_tracking(),antam.delete_order_request() FROM PUBLIC;
