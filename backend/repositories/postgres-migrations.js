import { readFile } from 'node:fs/promises';

const migrations = new URL('../../supabase/migrations/', import.meta.url);
const compactFiles = [
  '20261204021057_compact_account_profiles.sql',
  '20261204022956_compact_google_identity.sql',
  '20261204022958_compact_cart_header.sql',
  '20261204023000_compact_return_tracking.sql',
];
export async function initializePostgresSchema(
  store,
  { compactExistingAccounts = false } = {},
) {
  const [
    initial,
    rename,
    returnGoods,
    orderFulfillment,
    chatMessageProducts,
    userProfileFields,
    combosVouchersCart,
    ...compactions
  ] = await Promise.all([
    readFile(new URL('20261118000100_minhan.sql', migrations), 'utf8'),
    readFile(new URL('20261118180033_rename_schema_to_antam.sql', migrations), 'utf8'),
    readFile(new URL('20261119000100_hang_tra_ve.sql', migrations), 'utf8'),
    readFile(new URL('20261119000200_order_fulfillment_fields.sql', migrations), 'utf8'),
    readFile(new URL('20261119000300_chat_message_products.sql', migrations), 'utf8'),
    readFile(new URL('20261119000400_user_profile_fields.sql', migrations), 'utf8'),
    readFile(new URL('20261123000100_combos_vouchers_cart.sql', migrations), 'utf8'),
    ...compactFiles.map((file) => readFile(new URL(file, migrations), 'utf8')),
  ]);

  await store.transaction(async () => {
    const { present, previous } = await store.one(
      "SELECT to_regnamespace('antam') IS NOT NULL AS present, to_regnamespace('minhan') IS NOT NULL AS previous",
    );
    if (!present && !previous) {
      // The initial migration has its own transaction when run directly.
      await store.migrate(initial.replace(/^(BEGIN|COMMIT);\r?$/gm, ''));
    }
    await store.migrate(rename);
    const { compactReturns } = await store.one(
      "SELECT to_regclass('antam.yeu_cau_don_hang') IS NOT NULL AS \"compactReturns\"",
    );
    if (!compactReturns) await store.migrate(returnGoods);
    await store.migrate(orderFulfillment);
    await store.migrate(chatMessageProducts);
    await store.migrate(userProfileFields);
    await store.migrate(combosVouchersCart);
    const { present: legacyAccounts } = await store.one(
      `SELECT EXISTS (SELECT 1 FROM pg_catalog.pg_class WHERE relkind IN ('r','p')
        AND oid IN (to_regclass('antam.nhan_vien'),to_regclass('antam.gio_hang'),
          to_regclass('antam.google_accounts'),to_regclass('antam.hang_tra_ve'))) AS present`,
    );
    if (legacyAccounts && (present || previous) && !compactExistingAccounts) {
      throw new Error(
        'Sao lưu DB trước khi chạy npm run db:setup -- --compact-accounts.',
      );
    }
    for (const migration of compactions) await store.migrate(migration);
    await requireCompactAccountProfiles(store);
  });
}

export async function requireCompactAccountProfiles(store) {
  const { ready } = await store.one(`SELECT COUNT(*) = 2 AS ready
    FROM information_schema.columns
    WHERE table_schema='antam' AND table_name='nguoi_dung'
      AND column_name IN ('customer_registered','job_title')`);
  if (!ready)
    throw new Error('Cơ sở dữ liệu chưa được nâng cấp hồ sơ tài khoản.');
}

// Áp dụng các migration nhỏ còn thiếu khi ứng dụng khởi động (an toàn khi chạy nhiều lần).
// Trên Vercel không có bước chạy `npm run db:setup` sau mỗi lần cập nhật mã, nên bảng mới
// được tạo tại đây; nếu không đủ quyền thì ghi log và để ứng dụng tiếp tục chạy.
export async function applyPendingMigrations(store) {
  try {
    const exists = async () =>
      (await store.one("SELECT to_regclass('antam.hang_tra_ve') IS NOT NULL AS present"))
        .present;
    if (!(await exists())) {
      const returnGoods = await readFile(
        new URL('20261119000100_hang_tra_ve.sql', migrations),
        'utf8',
      );
      await store.transaction(async () => {
        // Kiểm tra lại trong giao dịch có khóa để hai phiên khởi động cùng lúc không tạo trùng.
        if (!(await exists())) await store.migrate(returnGoods);
      });
    }

    const col = await store.one(
      "SELECT COUNT(*)::int AS cnt FROM information_schema.columns WHERE table_schema='antam' AND table_name='don_hang' AND column_name='shipping_carrier'",
    );
    if (col && col.cnt === 0) {
      const orderFulfillment = await readFile(
        new URL('20261119000200_order_fulfillment_fields.sql', migrations),
        'utf8',
      );
      await store.transaction(async () => {
        await store.migrate(orderFulfillment);
      });
    }

    const msgCol = await store.one(
      "SELECT COUNT(*)::int AS cnt FROM information_schema.columns WHERE table_schema='antam' AND table_name='tin_nhan' AND column_name='products_json'",
    );
    if (msgCol && msgCol.cnt === 0) {
      const chatMessageProducts = await readFile(
        new URL('20261119000300_chat_message_products.sql', migrations),
        'utf8',
      );
      await store.transaction(async () => {
        await store.migrate(chatMessageProducts);
      });
    }

    const profileCol = await store.one(
      "SELECT COUNT(*)::int AS cnt FROM information_schema.columns WHERE table_schema='antam' AND table_name='nguoi_dung' AND column_name='birth_date'",
    );
    if (profileCol && profileCol.cnt === 0) {
      const userProfileFields = await readFile(
        new URL('20261119000400_user_profile_fields.sql', migrations),
        'utf8',
      );
      await store.transaction(async () => {
        await store.migrate(userProfileFields);
      });
    }

    const comboTbl = await store.one(
      "SELECT to_regclass('antam.combo_san_pham') IS NOT NULL AS present",
    );
    const cartSelectedCol = await store.one(
      "SELECT COUNT(*)::int AS cnt FROM information_schema.columns WHERE table_schema='antam' AND table_name='chi_tiet_gio_hang' AND column_name='selected'",
    );
    const promoScopeCol = await store.one(
      "SELECT COUNT(*)::int AS cnt FROM information_schema.columns WHERE table_schema='antam' AND table_name='khuyen_mai' AND column_name='apply_scope'",
    );
    if (
      !comboTbl?.present ||
      (cartSelectedCol && cartSelectedCol.cnt === 0) ||
      (promoScopeCol && promoScopeCol.cnt === 0)
    ) {
      const combosVouchersCart = await readFile(
        new URL('20261123000100_combos_vouchers_cart.sql', migrations),
        'utf8',
      );
      await store.transaction(async () => {
        await store.migrate(combosVouchersCart);
      });
    }
  } catch (error) {
    console.error('Chưa áp dụng được migration:', error.code || 'CONFIG');
  }
}
