-- ---------------------------------------------------------------------
-- Public-id uniqueness and query indexes
--
-- Public-id: these collections are fetched and updated by their public `id`, so a
-- duplicate id silently edits the wrong record. Partial, so a row with no public
-- id (possible when importing the backup) does not collide with another such row.
--
-- Query: gin(body jsonb_path_ops) cannot answer `body #>> '{field}' = $1`, which
-- is how the shim compiles every equality, range and sort. Without these btree
-- indexes every list endpoint is a sequential scan. Derived from the
-- create_index calls in server.py's startup hook plus the filter and sort keys
-- of every endpoint.
-- ---------------------------------------------------------------------

-- c_users.id
DO $crm$
BEGIN
    CREATE UNIQUE INDEX IF NOT EXISTS ux_c_users_id ON c_users ((body #>> '{id}'))
    WHERE ((body #>> '{id}') IS NOT NULL);
EXCEPTION WHEN others THEN
    RAISE WARNING 'index ux_c_users_id not created: %', SQLERRM;
END
$crm$;

-- c_roles.id
DO $crm$
BEGIN
    CREATE UNIQUE INDEX IF NOT EXISTS ux_c_roles_id ON c_roles ((body #>> '{id}'))
    WHERE ((body #>> '{id}') IS NOT NULL);
EXCEPTION WHEN others THEN
    RAISE WARNING 'index ux_c_roles_id not created: %', SQLERRM;
END
$crm$;

-- c_schema_migrations.id
DO $crm$
BEGIN
    CREATE UNIQUE INDEX IF NOT EXISTS ux_c_schema_migrations_id ON c_schema_migrations ((body #>> '{id}'))
    WHERE ((body #>> '{id}') IS NOT NULL);
EXCEPTION WHEN others THEN
    RAISE WARNING 'index ux_c_schema_migrations_id not created: %', SQLERRM;
END
$crm$;

-- c_settings.id
DO $crm$
BEGIN
    CREATE UNIQUE INDEX IF NOT EXISTS ux_c_settings_id ON c_settings ((body #>> '{id}'))
    WHERE ((body #>> '{id}') IS NOT NULL);
EXCEPTION WHEN others THEN
    RAISE WARNING 'index ux_c_settings_id not created: %', SQLERRM;
END
$crm$;

-- c_crm_config_sets.id
DO $crm$
BEGIN
    CREATE UNIQUE INDEX IF NOT EXISTS ux_c_crm_config_sets_id ON c_crm_config_sets ((body #>> '{id}'))
    WHERE ((body #>> '{id}') IS NOT NULL);
EXCEPTION WHEN others THEN
    RAISE WARNING 'index ux_c_crm_config_sets_id not created: %', SQLERRM;
END
$crm$;

-- c_webhook_settings.id
DO $crm$
BEGIN
    CREATE UNIQUE INDEX IF NOT EXISTS ux_c_webhook_settings_id ON c_webhook_settings ((body #>> '{id}'))
    WHERE ((body #>> '{id}') IS NOT NULL);
EXCEPTION WHEN others THEN
    RAISE WARNING 'index ux_c_webhook_settings_id not created: %', SQLERRM;
END
$crm$;

-- c_resend_settings.id
DO $crm$
BEGIN
    CREATE UNIQUE INDEX IF NOT EXISTS ux_c_resend_settings_id ON c_resend_settings ((body #>> '{id}'))
    WHERE ((body #>> '{id}') IS NOT NULL);
EXCEPTION WHEN others THEN
    RAISE WARNING 'index ux_c_resend_settings_id not created: %', SQLERRM;
END
$crm$;

-- c_meta_settings.id
DO $crm$
BEGIN
    CREATE UNIQUE INDEX IF NOT EXISTS ux_c_meta_settings_id ON c_meta_settings ((body #>> '{id}'))
    WHERE ((body #>> '{id}') IS NOT NULL);
EXCEPTION WHEN others THEN
    RAISE WARNING 'index ux_c_meta_settings_id not created: %', SQLERRM;
END
$crm$;

-- c_tally_settings.id
DO $crm$
BEGIN
    CREATE UNIQUE INDEX IF NOT EXISTS ux_c_tally_settings_id ON c_tally_settings ((body #>> '{id}'))
    WHERE ((body #>> '{id}') IS NOT NULL);
EXCEPTION WHEN others THEN
    RAISE WARNING 'index ux_c_tally_settings_id not created: %', SQLERRM;
END
$crm$;

-- c_leads.id
DO $crm$
BEGIN
    CREATE UNIQUE INDEX IF NOT EXISTS ux_c_leads_id ON c_leads ((body #>> '{id}'))
    WHERE ((body #>> '{id}') IS NOT NULL);
EXCEPTION WHEN others THEN
    RAISE WARNING 'index ux_c_leads_id not created: %', SQLERRM;
END
$crm$;

-- c_customers.id
DO $crm$
BEGIN
    CREATE UNIQUE INDEX IF NOT EXISTS ux_c_customers_id ON c_customers ((body #>> '{id}'))
    WHERE ((body #>> '{id}') IS NOT NULL);
EXCEPTION WHEN others THEN
    RAISE WARNING 'index ux_c_customers_id not created: %', SQLERRM;
END
$crm$;

-- c_contacts.id
DO $crm$
BEGIN
    CREATE UNIQUE INDEX IF NOT EXISTS ux_c_contacts_id ON c_contacts ((body #>> '{id}'))
    WHERE ((body #>> '{id}') IS NOT NULL);
EXCEPTION WHEN others THEN
    RAISE WARNING 'index ux_c_contacts_id not created: %', SQLERRM;
END
$crm$;

-- c_products.id
DO $crm$
BEGIN
    CREATE UNIQUE INDEX IF NOT EXISTS ux_c_products_id ON c_products ((body #>> '{id}'))
    WHERE ((body #>> '{id}') IS NOT NULL);
EXCEPTION WHEN others THEN
    RAISE WARNING 'index ux_c_products_id not created: %', SQLERRM;
END
$crm$;

-- c_brands.id
DO $crm$
BEGIN
    CREATE UNIQUE INDEX IF NOT EXISTS ux_c_brands_id ON c_brands ((body #>> '{id}'))
    WHERE ((body #>> '{id}') IS NOT NULL);
EXCEPTION WHEN others THEN
    RAISE WARNING 'index ux_c_brands_id not created: %', SQLERRM;
END
$crm$;

-- c_product_categories.id
DO $crm$
BEGIN
    CREATE UNIQUE INDEX IF NOT EXISTS ux_c_product_categories_id ON c_product_categories ((body #>> '{id}'))
    WHERE ((body #>> '{id}') IS NOT NULL);
EXCEPTION WHEN others THEN
    RAISE WARNING 'index ux_c_product_categories_id not created: %', SQLERRM;
END
$crm$;

-- c_product_attributes.id
DO $crm$
BEGIN
    CREATE UNIQUE INDEX IF NOT EXISTS ux_c_product_attributes_id ON c_product_attributes ((body #>> '{id}'))
    WHERE ((body #>> '{id}') IS NOT NULL);
EXCEPTION WHEN others THEN
    RAISE WARNING 'index ux_c_product_attributes_id not created: %', SQLERRM;
END
$crm$;

-- c_packages.id
DO $crm$
BEGIN
    CREATE UNIQUE INDEX IF NOT EXISTS ux_c_packages_id ON c_packages ((body #>> '{id}'))
    WHERE ((body #>> '{id}') IS NOT NULL);
EXCEPTION WHEN others THEN
    RAISE WARNING 'index ux_c_packages_id not created: %', SQLERRM;
END
$crm$;

-- c_projects.id
DO $crm$
BEGIN
    CREATE UNIQUE INDEX IF NOT EXISTS ux_c_projects_id ON c_projects ((body #>> '{id}'))
    WHERE ((body #>> '{id}') IS NOT NULL);
EXCEPTION WHEN others THEN
    RAISE WARNING 'index ux_c_projects_id not created: %', SQLERRM;
END
$crm$;

-- c_project_documents.id
DO $crm$
BEGIN
    CREATE UNIQUE INDEX IF NOT EXISTS ux_c_project_documents_id ON c_project_documents ((body #>> '{id}'))
    WHERE ((body #>> '{id}') IS NOT NULL);
EXCEPTION WHEN others THEN
    RAISE WARNING 'index ux_c_project_documents_id not created: %', SQLERRM;
END
$crm$;

-- c_quotations.id
DO $crm$
BEGIN
    CREATE UNIQUE INDEX IF NOT EXISTS ux_c_quotations_id ON c_quotations ((body #>> '{id}'))
    WHERE ((body #>> '{id}') IS NOT NULL);
EXCEPTION WHEN others THEN
    RAISE WARNING 'index ux_c_quotations_id not created: %', SQLERRM;
END
$crm$;

-- c_purchase_orders.id
DO $crm$
BEGIN
    CREATE UNIQUE INDEX IF NOT EXISTS ux_c_purchase_orders_id ON c_purchase_orders ((body #>> '{id}'))
    WHERE ((body #>> '{id}') IS NOT NULL);
EXCEPTION WHEN others THEN
    RAISE WARNING 'index ux_c_purchase_orders_id not created: %', SQLERRM;
END
$crm$;

-- c_boqs.id
DO $crm$
BEGIN
    CREATE UNIQUE INDEX IF NOT EXISTS ux_c_boqs_id ON c_boqs ((body #>> '{id}'))
    WHERE ((body #>> '{id}') IS NOT NULL);
EXCEPTION WHEN others THEN
    RAISE WARNING 'index ux_c_boqs_id not created: %', SQLERRM;
END
$crm$;

-- c_work_orders.id
DO $crm$
BEGIN
    CREATE UNIQUE INDEX IF NOT EXISTS ux_c_work_orders_id ON c_work_orders ((body #>> '{id}'))
    WHERE ((body #>> '{id}') IS NOT NULL);
EXCEPTION WHEN others THEN
    RAISE WARNING 'index ux_c_work_orders_id not created: %', SQLERRM;
END
$crm$;

-- c_accounting.id
DO $crm$
BEGIN
    CREATE UNIQUE INDEX IF NOT EXISTS ux_c_accounting_id ON c_accounting ((body #>> '{id}'))
    WHERE ((body #>> '{id}') IS NOT NULL);
EXCEPTION WHEN others THEN
    RAISE WARNING 'index ux_c_accounting_id not created: %', SQLERRM;
END
$crm$;

-- c_invoices.id
DO $crm$
BEGIN
    CREATE UNIQUE INDEX IF NOT EXISTS ux_c_invoices_id ON c_invoices ((body #>> '{id}'))
    WHERE ((body #>> '{id}') IS NOT NULL);
EXCEPTION WHEN others THEN
    RAISE WARNING 'index ux_c_invoices_id not created: %', SQLERRM;
END
$crm$;

-- c_events.id
DO $crm$
BEGIN
    CREATE UNIQUE INDEX IF NOT EXISTS ux_c_events_id ON c_events ((body #>> '{id}'))
    WHERE ((body #>> '{id}') IS NOT NULL);
EXCEPTION WHEN others THEN
    RAISE WARNING 'index ux_c_events_id not created: %', SQLERRM;
END
$crm$;

-- c_tasks.id
DO $crm$
BEGIN
    CREATE UNIQUE INDEX IF NOT EXISTS ux_c_tasks_id ON c_tasks ((body #>> '{id}'))
    WHERE ((body #>> '{id}') IS NOT NULL);
EXCEPTION WHEN others THEN
    RAISE WARNING 'index ux_c_tasks_id not created: %', SQLERRM;
END
$crm$;

-- c_shipments.id
DO $crm$
BEGIN
    CREATE UNIQUE INDEX IF NOT EXISTS ux_c_shipments_id ON c_shipments ((body #>> '{id}'))
    WHERE ((body #>> '{id}') IS NOT NULL);
EXCEPTION WHEN others THEN
    RAISE WARNING 'index ux_c_shipments_id not created: %', SQLERRM;
END
$crm$;

-- c_bookings.id
DO $crm$
BEGIN
    CREATE UNIQUE INDEX IF NOT EXISTS ux_c_bookings_id ON c_bookings ((body #>> '{id}'))
    WHERE ((body #>> '{id}') IS NOT NULL);
EXCEPTION WHEN others THEN
    RAISE WARNING 'index ux_c_bookings_id not created: %', SQLERRM;
END
$crm$;

-- c_design_tasks.id
DO $crm$
BEGIN
    CREATE UNIQUE INDEX IF NOT EXISTS ux_c_design_tasks_id ON c_design_tasks ((body #>> '{id}'))
    WHERE ((body #>> '{id}') IS NOT NULL);
EXCEPTION WHEN others THEN
    RAISE WARNING 'index ux_c_design_tasks_id not created: %', SQLERRM;
END
$crm$;

-- c_suppliers.id
DO $crm$
BEGIN
    CREATE UNIQUE INDEX IF NOT EXISTS ux_c_suppliers_id ON c_suppliers ((body #>> '{id}'))
    WHERE ((body #>> '{id}') IS NOT NULL);
EXCEPTION WHEN others THEN
    RAISE WARNING 'index ux_c_suppliers_id not created: %', SQLERRM;
END
$crm$;

-- c_social_posts.id
DO $crm$
BEGIN
    CREATE UNIQUE INDEX IF NOT EXISTS ux_c_social_posts_id ON c_social_posts ((body #>> '{id}'))
    WHERE ((body #>> '{id}') IS NOT NULL);
EXCEPTION WHEN others THEN
    RAISE WARNING 'index ux_c_social_posts_id not created: %', SQLERRM;
END
$crm$;

-- c_campaigns.id
DO $crm$
BEGIN
    CREATE UNIQUE INDEX IF NOT EXISTS ux_c_campaigns_id ON c_campaigns ((body #>> '{id}'))
    WHERE ((body #>> '{id}') IS NOT NULL);
EXCEPTION WHEN others THEN
    RAISE WARNING 'index ux_c_campaigns_id not created: %', SQLERRM;
END
$crm$;

-- c_amcs.id
DO $crm$
BEGIN
    CREATE UNIQUE INDEX IF NOT EXISTS ux_c_amcs_id ON c_amcs ((body #>> '{id}'))
    WHERE ((body #>> '{id}') IS NOT NULL);
EXCEPTION WHEN others THEN
    RAISE WARNING 'index ux_c_amcs_id not created: %', SQLERRM;
END
$crm$;

-- c_inventory.id
DO $crm$
BEGIN
    CREATE UNIQUE INDEX IF NOT EXISTS ux_c_inventory_id ON c_inventory ((body #>> '{id}'))
    WHERE ((body #>> '{id}') IS NOT NULL);
EXCEPTION WHEN others THEN
    RAISE WARNING 'index ux_c_inventory_id not created: %', SQLERRM;
END
$crm$;

-- c_reports.id
DO $crm$
BEGIN
    CREATE UNIQUE INDEX IF NOT EXISTS ux_c_reports_id ON c_reports ((body #>> '{id}'))
    WHERE ((body #>> '{id}') IS NOT NULL);
EXCEPTION WHEN others THEN
    RAISE WARNING 'index ux_c_reports_id not created: %', SQLERRM;
END
$crm$;

-- c_sales_targets.id
DO $crm$
BEGIN
    CREATE UNIQUE INDEX IF NOT EXISTS ux_c_sales_targets_id ON c_sales_targets ((body #>> '{id}'))
    WHERE ((body #>> '{id}') IS NOT NULL);
EXCEPTION WHEN others THEN
    RAISE WARNING 'index ux_c_sales_targets_id not created: %', SQLERRM;
END
$crm$;

-- c_module_records.id
DO $crm$
BEGIN
    CREATE UNIQUE INDEX IF NOT EXISTS ux_c_module_records_id ON c_module_records ((body #>> '{id}'))
    WHERE ((body #>> '{id}') IS NOT NULL);
EXCEPTION WHEN others THEN
    RAISE WARNING 'index ux_c_module_records_id not created: %', SQLERRM;
END
$crm$;

-- c_portal_access.id
DO $crm$
BEGIN
    CREATE UNIQUE INDEX IF NOT EXISTS ux_c_portal_access_id ON c_portal_access ((body #>> '{id}'))
    WHERE ((body #>> '{id}') IS NOT NULL);
EXCEPTION WHEN others THEN
    RAISE WARNING 'index ux_c_portal_access_id not created: %', SQLERRM;
END
$crm$;

-- c_users.email
DO $crm$
BEGIN
    CREATE UNIQUE INDEX IF NOT EXISTS ux_c_users_email ON c_users ((body #>> '{email}'))
    WHERE ((body #>> '{email}') IS NOT NULL);
EXCEPTION WHEN others THEN
    RAISE WARNING 'index ux_c_users_email not created: %', SQLERRM;
END
$crm$;

-- c_users.role
CREATE INDEX IF NOT EXISTS ix_c_users_role ON c_users ((body #>> '{role}'));

-- c_users.name
CREATE INDEX IF NOT EXISTS ix_c_users_name ON c_users ((body #>> '{name}'));

-- c_roles.name
DO $crm$
BEGIN
    CREATE UNIQUE INDEX IF NOT EXISTS ux_c_roles_name ON c_roles ((body #>> '{name}'))
    WHERE ((body #>> '{name}') IS NOT NULL);
EXCEPTION WHEN others THEN
    RAISE WARNING 'index ux_c_roles_name not created: %', SQLERRM;
END
$crm$;

-- c_settings.key
DO $crm$
BEGIN
    CREATE UNIQUE INDEX IF NOT EXISTS ux_c_settings_key ON c_settings ((body #>> '{key}'))
    WHERE ((body #>> '{key}') IS NOT NULL);
EXCEPTION WHEN others THEN
    RAISE WARNING 'index ux_c_settings_key not created: %', SQLERRM;
END
$crm$;

-- c_crm_config_sets.key
DO $crm$
BEGIN
    CREATE UNIQUE INDEX IF NOT EXISTS ux_c_crm_config_sets_key ON c_crm_config_sets ((body #>> '{key}'))
    WHERE ((body #>> '{key}') IS NOT NULL);
EXCEPTION WHEN others THEN
    RAISE WARNING 'index ux_c_crm_config_sets_key not created: %', SQLERRM;
END
$crm$;

-- c_notification_rules.event
CREATE INDEX IF NOT EXISTS ix_c_notification_rules_event ON c_notification_rules ((body #>> '{event}'));

-- c_audit_logs.user_id
CREATE INDEX IF NOT EXISTS ix_c_audit_logs_user_id ON c_audit_logs ((body #>> '{user_id}'));

-- c_audit_logs.record_type
CREATE INDEX IF NOT EXISTS ix_c_audit_logs_record_type ON c_audit_logs ((body #>> '{record_type}'));

-- c_audit_logs.record_id
CREATE INDEX IF NOT EXISTS ix_c_audit_logs_record_id ON c_audit_logs ((body #>> '{record_id}'));

-- c_audit_logs.created_at
CREATE INDEX IF NOT EXISTS ix_c_audit_logs_created_at ON c_audit_logs ((body #>> '{created_at}'));

-- c_activity_logs.user_id
CREATE INDEX IF NOT EXISTS ix_c_activity_logs_user_id ON c_activity_logs ((body #>> '{user_id}'));

-- c_activity_logs.module
CREATE INDEX IF NOT EXISTS ix_c_activity_logs_module ON c_activity_logs ((body #>> '{module}'));

-- c_activity_logs.record_id
CREATE INDEX IF NOT EXISTS ix_c_activity_logs_record_id ON c_activity_logs ((body #>> '{record_id}'));

-- c_activity_logs.created_at
CREATE INDEX IF NOT EXISTS ix_c_activity_logs_created_at ON c_activity_logs ((body #>> '{created_at}'));

-- c_dashboard_layouts.user_id
DO $crm$
BEGIN
    CREATE UNIQUE INDEX IF NOT EXISTS ux_c_dashboard_layouts_user_id ON c_dashboard_layouts ((body #>> '{user_id}'))
    WHERE ((body #>> '{user_id}') IS NOT NULL);
EXCEPTION WHEN others THEN
    RAISE WARNING 'index ux_c_dashboard_layouts_user_id not created: %', SQLERRM;
END
$crm$;

-- c_sidebar_layouts.user_id
DO $crm$
BEGIN
    CREATE UNIQUE INDEX IF NOT EXISTS ux_c_sidebar_layouts_user_id ON c_sidebar_layouts ((body #>> '{user_id}'))
    WHERE ((body #>> '{user_id}') IS NOT NULL);
EXCEPTION WHEN others THEN
    RAISE WARNING 'index ux_c_sidebar_layouts_user_id not created: %', SQLERRM;
END
$crm$;

-- c_leads.assigned_to
CREATE INDEX IF NOT EXISTS ix_c_leads_assigned_to ON c_leads ((body #>> '{assigned_to}'));

-- c_leads.stage
CREATE INDEX IF NOT EXISTS ix_c_leads_stage ON c_leads ((body #>> '{stage}'));

-- c_leads.stage_id
CREATE INDEX IF NOT EXISTS ix_c_leads_stage_id ON c_leads ((body #>> '{stage_id}'));

-- c_leads.source
CREATE INDEX IF NOT EXISTS ix_c_leads_source ON c_leads ((body #>> '{source}'));

-- c_leads.customer_id
CREATE INDEX IF NOT EXISTS ix_c_leads_customer_id ON c_leads ((body #>> '{customer_id}'));

-- c_leads.created_by
CREATE INDEX IF NOT EXISTS ix_c_leads_created_by ON c_leads ((body #>> '{created_by}'));

-- c_leads.email
CREATE INDEX IF NOT EXISTS ix_c_leads_email ON c_leads ((body #>> '{email}'));

-- c_leads.created_at
CREATE INDEX IF NOT EXISTS ix_c_leads_created_at ON c_leads ((body #>> '{created_at}'));

-- c_leads.follow_up_date
CREATE INDEX IF NOT EXISTS ix_c_leads_follow_up_date ON c_leads ((body #>> '{follow_up_date}'));

-- c_leads.expected_close_date
CREATE INDEX IF NOT EXISTS ix_c_leads_expected_close_date ON c_leads ((body #>> '{expected_close_date}'));

-- c_leads.assigned_to+stage
CREATE INDEX IF NOT EXISTS ix_c_leads_assigned_to_stage ON c_leads ((body #>> '{assigned_to}'), (body #>> '{stage}'));

-- c_activities.lead_id
CREATE INDEX IF NOT EXISTS ix_c_activities_lead_id ON c_activities ((body #>> '{lead_id}'));

-- c_activities.user_id
CREATE INDEX IF NOT EXISTS ix_c_activities_user_id ON c_activities ((body #>> '{user_id}'));

-- c_activities.project_id
CREATE INDEX IF NOT EXISTS ix_c_activities_project_id ON c_activities ((body #>> '{project_id}'));

-- c_activities.created_at
CREATE INDEX IF NOT EXISTS ix_c_activities_created_at ON c_activities ((body #>> '{created_at}'));

-- c_activities.follow_up_at
CREATE INDEX IF NOT EXISTS ix_c_activities_follow_up_at ON c_activities ((body #>> '{follow_up_at}'));

-- c_follow_ups.lead_id
CREATE INDEX IF NOT EXISTS ix_c_follow_ups_lead_id ON c_follow_ups ((body #>> '{lead_id}'));

-- c_follow_ups.created_by
CREATE INDEX IF NOT EXISTS ix_c_follow_ups_created_by ON c_follow_ups ((body #>> '{created_by}'));

-- c_follow_ups.status
CREATE INDEX IF NOT EXISTS ix_c_follow_ups_status ON c_follow_ups ((body #>> '{status}'));

-- c_follow_ups.follow_up_date
CREATE INDEX IF NOT EXISTS ix_c_follow_ups_follow_up_date ON c_follow_ups ((body #>> '{follow_up_date}'));

-- c_contact_attempts.lead_id
CREATE INDEX IF NOT EXISTS ix_c_contact_attempts_lead_id ON c_contact_attempts ((body #>> '{lead_id}'));

-- c_contact_attempts.created_at
CREATE INDEX IF NOT EXISTS ix_c_contact_attempts_created_at ON c_contact_attempts ((body #>> '{created_at}'));

-- c_lead_qualifications.lead_id
CREATE INDEX IF NOT EXISTS ix_c_lead_qualifications_lead_id ON c_lead_qualifications ((body #>> '{lead_id}'));

-- c_lost_leads.lead_id
DO $crm$
BEGIN
    CREATE UNIQUE INDEX IF NOT EXISTS ux_c_lost_leads_lead_id ON c_lost_leads ((body #>> '{lead_id}'))
    WHERE ((body #>> '{lead_id}') IS NOT NULL);
EXCEPTION WHEN others THEN
    RAISE WARNING 'index ux_c_lost_leads_lead_id not created: %', SQLERRM;
END
$crm$;

-- c_lost_leads.reason
CREATE INDEX IF NOT EXISTS ix_c_lost_leads_reason ON c_lost_leads ((body #>> '{reason}'));

-- c_requirement_discussions.lead_id
CREATE INDEX IF NOT EXISTS ix_c_requirement_discussions_lead_id ON c_requirement_discussions ((body #>> '{lead_id}'));

-- c_negotiations.lead_id
CREATE INDEX IF NOT EXISTS ix_c_negotiations_lead_id ON c_negotiations ((body #>> '{lead_id}'));

-- c_negotiations.quotation_id
CREATE INDEX IF NOT EXISTS ix_c_negotiations_quotation_id ON c_negotiations ((body #>> '{quotation_id}'));

-- c_notifications.user_id
CREATE INDEX IF NOT EXISTS ix_c_notifications_user_id ON c_notifications ((body #>> '{user_id}'));

-- c_notifications.read
CREATE INDEX IF NOT EXISTS ix_c_notifications_read ON c_notifications ((body #>> '{read}'));

-- c_notifications.created_at
CREATE INDEX IF NOT EXISTS ix_c_notifications_created_at ON c_notifications ((body #>> '{created_at}'));

-- c_notifications.user_id+read
CREATE INDEX IF NOT EXISTS ix_c_notifications_user_id_read ON c_notifications ((body #>> '{user_id}'), (body #>> '{read}'));

-- c_sales_targets.user_id
CREATE INDEX IF NOT EXISTS ix_c_sales_targets_user_id ON c_sales_targets ((body #>> '{user_id}'));

-- c_reports.generated_by
CREATE INDEX IF NOT EXISTS ix_c_reports_generated_by ON c_reports ((body #>> '{generated_by}'));

-- c_reports.generated_at
CREATE INDEX IF NOT EXISTS ix_c_reports_generated_at ON c_reports ((body #>> '{generated_at}'));

-- c_module_records.module
CREATE INDEX IF NOT EXISTS ix_c_module_records_module ON c_module_records ((body #>> '{module}'));

-- c_portal_access.user_id
CREATE INDEX IF NOT EXISTS ix_c_portal_access_user_id ON c_portal_access ((body #>> '{user_id}'));

-- c_customers.name
CREATE INDEX IF NOT EXISTS ix_c_customers_name ON c_customers ((body #>> '{name}'));

-- c_customers.email
CREATE INDEX IF NOT EXISTS ix_c_customers_email ON c_customers ((body #>> '{email}'));

-- c_contacts.name
CREATE INDEX IF NOT EXISTS ix_c_contacts_name ON c_contacts ((body #>> '{name}'));

-- c_contacts.email
CREATE INDEX IF NOT EXISTS ix_c_contacts_email ON c_contacts ((body #>> '{email}'));

-- c_contacts.customer_id
CREATE INDEX IF NOT EXISTS ix_c_contacts_customer_id ON c_contacts ((body #>> '{customer_id}'));

-- c_contacts.company
CREATE INDEX IF NOT EXISTS ix_c_contacts_company ON c_contacts ((body #>> '{company}'));

-- c_brands.name
DO $crm$
BEGIN
    CREATE UNIQUE INDEX IF NOT EXISTS ux_c_brands_name ON c_brands ((body #>> '{name}'))
    WHERE ((body #>> '{name}') IS NOT NULL);
EXCEPTION WHEN others THEN
    RAISE WARNING 'index ux_c_brands_name not created: %', SQLERRM;
END
$crm$;

-- c_products.brand_id
CREATE INDEX IF NOT EXISTS ix_c_products_brand_id ON c_products ((body #>> '{brand_id}'));

-- c_products.category_id
CREATE INDEX IF NOT EXISTS ix_c_products_category_id ON c_products ((body #>> '{category_id}'));

-- c_products.sku
DO $crm$
BEGIN
    CREATE UNIQUE INDEX IF NOT EXISTS ux_c_products_sku ON c_products ((body #>> '{sku}'))
    WHERE ((body #>> '{sku}') IS NOT NULL);
EXCEPTION WHEN others THEN
    RAISE WARNING 'index ux_c_products_sku not created: %', SQLERRM;
END
$crm$;

-- c_products.status
CREATE INDEX IF NOT EXISTS ix_c_products_status ON c_products ((body #>> '{status}'));

-- c_products.name
CREATE INDEX IF NOT EXISTS ix_c_products_name ON c_products ((body #>> '{name}'));

-- c_product_categories.name
DO $crm$
BEGIN
    CREATE UNIQUE INDEX IF NOT EXISTS ux_c_product_categories_name ON c_product_categories ((body #>> '{name}'))
    WHERE ((body #>> '{name}') IS NOT NULL);
EXCEPTION WHEN others THEN
    RAISE WARNING 'index ux_c_product_categories_name not created: %', SQLERRM;
END
$crm$;

-- c_product_categories.parent_id
CREATE INDEX IF NOT EXISTS ix_c_product_categories_parent_id ON c_product_categories ((body #>> '{parent_id}'));

-- c_product_attributes.name
DO $crm$
BEGIN
    CREATE UNIQUE INDEX IF NOT EXISTS ux_c_product_attributes_name ON c_product_attributes ((body #>> '{name}'))
    WHERE ((body #>> '{name}') IS NOT NULL);
EXCEPTION WHEN others THEN
    RAISE WARNING 'index ux_c_product_attributes_name not created: %', SQLERRM;
END
$crm$;

-- c_packages.name
CREATE INDEX IF NOT EXISTS ix_c_packages_name ON c_packages ((body #>> '{name}'));

-- c_inventory.product_id
CREATE INDEX IF NOT EXISTS ix_c_inventory_product_id ON c_inventory ((body #>> '{product_id}'));

-- c_inventory.shipment_id
CREATE INDEX IF NOT EXISTS ix_c_inventory_shipment_id ON c_inventory ((body #>> '{shipment_id}'));

-- c_inventory.status
CREATE INDEX IF NOT EXISTS ix_c_inventory_status ON c_inventory ((body #>> '{status}'));

-- c_inventory.created_at
CREATE INDEX IF NOT EXISTS ix_c_inventory_created_at ON c_inventory ((body #>> '{created_at}'));

-- c_amcs.status
CREATE INDEX IF NOT EXISTS ix_c_amcs_status ON c_amcs ((body #>> '{status}'));

-- c_amcs.end_date
CREATE INDEX IF NOT EXISTS ix_c_amcs_end_date ON c_amcs ((body #>> '{end_date}'));

-- c_amcs.customer_id
CREATE INDEX IF NOT EXISTS ix_c_amcs_customer_id ON c_amcs ((body #>> '{customer_id}'));

-- c_quotations.lead_id
CREATE INDEX IF NOT EXISTS ix_c_quotations_lead_id ON c_quotations ((body #>> '{lead_id}'));

-- c_quotations.created_by
CREATE INDEX IF NOT EXISTS ix_c_quotations_created_by ON c_quotations ((body #>> '{created_by}'));

-- c_quotations.status
CREATE INDEX IF NOT EXISTS ix_c_quotations_status ON c_quotations ((body #>> '{status}'));

-- c_quotations.quote_status
CREATE INDEX IF NOT EXISTS ix_c_quotations_quote_status ON c_quotations ((body #>> '{quote_status}'));

-- c_quotations.customer_id
CREATE INDEX IF NOT EXISTS ix_c_quotations_customer_id ON c_quotations ((body #>> '{customer_id}'));

-- c_quotations.project_id
CREATE INDEX IF NOT EXISTS ix_c_quotations_project_id ON c_quotations ((body #>> '{project_id}'));

-- c_quotations.created_at
CREATE INDEX IF NOT EXISTS ix_c_quotations_created_at ON c_quotations ((body #>> '{created_at}'));

-- c_quotations.due_date
CREATE INDEX IF NOT EXISTS ix_c_quotations_due_date ON c_quotations ((body #>> '{due_date}'));

-- c_quotations.share_token
DO $crm$
BEGIN
    CREATE UNIQUE INDEX IF NOT EXISTS ux_c_quotations_share_token ON c_quotations ((body #>> '{share_token}'))
    WHERE ((body #>> '{share_token}') IS NOT NULL);
EXCEPTION WHEN others THEN
    RAISE WARNING 'index ux_c_quotations_share_token not created: %', SQLERRM;
END
$crm$;

-- c_purchase_orders.po_no
DO $crm$
BEGIN
    CREATE UNIQUE INDEX IF NOT EXISTS ux_c_purchase_orders_po_no ON c_purchase_orders ((body #>> '{po_no}'))
    WHERE ((body #>> '{po_no}') IS NOT NULL);
EXCEPTION WHEN others THEN
    RAISE WARNING 'index ux_c_purchase_orders_po_no not created: %', SQLERRM;
END
$crm$;

-- c_purchase_orders.supplier_id
CREATE INDEX IF NOT EXISTS ix_c_purchase_orders_supplier_id ON c_purchase_orders ((body #>> '{supplier_id}'));

-- c_purchase_orders.customer_id
CREATE INDEX IF NOT EXISTS ix_c_purchase_orders_customer_id ON c_purchase_orders ((body #>> '{customer_id}'));

-- c_purchase_orders.quotation_id
CREATE INDEX IF NOT EXISTS ix_c_purchase_orders_quotation_id ON c_purchase_orders ((body #>> '{quotation_id}'));

-- c_purchase_orders.lead_id
CREATE INDEX IF NOT EXISTS ix_c_purchase_orders_lead_id ON c_purchase_orders ((body #>> '{lead_id}'));

-- c_purchase_orders.project_id
CREATE INDEX IF NOT EXISTS ix_c_purchase_orders_project_id ON c_purchase_orders ((body #>> '{project_id}'));

-- c_purchase_orders.direction
CREATE INDEX IF NOT EXISTS ix_c_purchase_orders_direction ON c_purchase_orders ((body #>> '{direction}'));

-- c_purchase_orders.status
CREATE INDEX IF NOT EXISTS ix_c_purchase_orders_status ON c_purchase_orders ((body #>> '{status}'));

-- c_purchase_orders.created_at
CREATE INDEX IF NOT EXISTS ix_c_purchase_orders_created_at ON c_purchase_orders ((body #>> '{created_at}'));

-- c_boqs.lead_id
CREATE INDEX IF NOT EXISTS ix_c_boqs_lead_id ON c_boqs ((body #>> '{lead_id}'));

-- c_boqs.status
CREATE INDEX IF NOT EXISTS ix_c_boqs_status ON c_boqs ((body #>> '{status}'));

-- c_work_orders.customer_id
CREATE INDEX IF NOT EXISTS ix_c_work_orders_customer_id ON c_work_orders ((body #>> '{customer_id}'));

-- c_work_orders.assigned_to
CREATE INDEX IF NOT EXISTS ix_c_work_orders_assigned_to ON c_work_orders ((body #>> '{assigned_to}'));

-- c_work_orders.status
CREATE INDEX IF NOT EXISTS ix_c_work_orders_status ON c_work_orders ((body #>> '{status}'));

-- c_work_orders.scheduled_date
CREATE INDEX IF NOT EXISTS ix_c_work_orders_scheduled_date ON c_work_orders ((body #>> '{scheduled_date}'));

-- c_shipments.status
CREATE INDEX IF NOT EXISTS ix_c_shipments_status ON c_shipments ((body #>> '{status}'));

-- c_shipments.eta
CREATE INDEX IF NOT EXISTS ix_c_shipments_eta ON c_shipments ((body #>> '{eta}'));

-- c_shipments.oem
CREATE INDEX IF NOT EXISTS ix_c_shipments_oem ON c_shipments ((body #>> '{oem}'));

-- c_shipments.created_at
CREATE INDEX IF NOT EXISTS ix_c_shipments_created_at ON c_shipments ((body #>> '{created_at}'));

-- c_bookings.service
CREATE INDEX IF NOT EXISTS ix_c_bookings_service ON c_bookings ((body #>> '{service}'));

-- c_bookings.date
CREATE INDEX IF NOT EXISTS ix_c_bookings_date ON c_bookings ((body #>> '{date}'));

-- c_design_tasks.lead_id
CREATE INDEX IF NOT EXISTS ix_c_design_tasks_lead_id ON c_design_tasks ((body #>> '{lead_id}'));

-- c_design_tasks.assigned_to
CREATE INDEX IF NOT EXISTS ix_c_design_tasks_assigned_to ON c_design_tasks ((body #>> '{assigned_to}'));

-- c_design_tasks.status
CREATE INDEX IF NOT EXISTS ix_c_design_tasks_status ON c_design_tasks ((body #>> '{status}'));

-- c_accounting.doc_no
CREATE INDEX IF NOT EXISTS ix_c_accounting_doc_no ON c_accounting ((body #>> '{doc_no}'));

-- c_accounting.type
CREATE INDEX IF NOT EXISTS ix_c_accounting_type ON c_accounting ((body #>> '{type}'));

-- c_accounting.status
CREATE INDEX IF NOT EXISTS ix_c_accounting_status ON c_accounting ((body #>> '{status}'));

-- c_accounting.date
CREATE INDEX IF NOT EXISTS ix_c_accounting_date ON c_accounting ((body #>> '{date}'));

-- c_invoices.invoice_no
DO $crm$
BEGIN
    CREATE UNIQUE INDEX IF NOT EXISTS ux_c_invoices_invoice_no ON c_invoices ((body #>> '{invoice_no}'))
    WHERE ((body #>> '{invoice_no}') IS NOT NULL);
EXCEPTION WHEN others THEN
    RAISE WARNING 'index ux_c_invoices_invoice_no not created: %', SQLERRM;
END
$crm$;

-- c_invoices.customer_name
CREATE INDEX IF NOT EXISTS ix_c_invoices_customer_name ON c_invoices ((body #>> '{customer_name}'));

-- c_invoices.quotation_id
CREATE INDEX IF NOT EXISTS ix_c_invoices_quotation_id ON c_invoices ((body #>> '{quotation_id}'));

-- c_invoices.po_id
CREATE INDEX IF NOT EXISTS ix_c_invoices_po_id ON c_invoices ((body #>> '{po_id}'));

-- c_invoices.status
CREATE INDEX IF NOT EXISTS ix_c_invoices_status ON c_invoices ((body #>> '{status}'));

-- c_invoices.due_date
CREATE INDEX IF NOT EXISTS ix_c_invoices_due_date ON c_invoices ((body #>> '{due_date}'));

-- c_suppliers.name
CREATE INDEX IF NOT EXISTS ix_c_suppliers_name ON c_suppliers ((body #>> '{name}'));

-- c_brand_requests.user_id
CREATE INDEX IF NOT EXISTS ix_c_brand_requests_user_id ON c_brand_requests ((body #>> '{user_id}'));

-- c_brand_requests.brand
CREATE INDEX IF NOT EXISTS ix_c_brand_requests_brand ON c_brand_requests ((body #>> '{brand}'));

-- c_brand_requests.status
CREATE INDEX IF NOT EXISTS ix_c_brand_requests_status ON c_brand_requests ((body #>> '{status}'));

-- c_projects.project_no
DO $crm$
BEGIN
    CREATE UNIQUE INDEX IF NOT EXISTS ux_c_projects_project_no ON c_projects ((body #>> '{project_no}'))
    WHERE ((body #>> '{project_no}') IS NOT NULL);
EXCEPTION WHEN others THEN
    RAISE WARNING 'index ux_c_projects_project_no not created: %', SQLERRM;
END
$crm$;

-- c_projects.name
CREATE INDEX IF NOT EXISTS ix_c_projects_name ON c_projects ((body #>> '{name}'));

-- c_projects.created_by
CREATE INDEX IF NOT EXISTS ix_c_projects_created_by ON c_projects ((body #>> '{created_by}'));

-- c_projects.manager_id
CREATE INDEX IF NOT EXISTS ix_c_projects_manager_id ON c_projects ((body #>> '{manager_id}'));

-- c_projects.stage_id
CREATE INDEX IF NOT EXISTS ix_c_projects_stage_id ON c_projects ((body #>> '{stage_id}'));

-- c_projects.status
CREATE INDEX IF NOT EXISTS ix_c_projects_status ON c_projects ((body #>> '{status}'));

-- c_projects.lead_id
CREATE INDEX IF NOT EXISTS ix_c_projects_lead_id ON c_projects ((body #>> '{lead_id}'));

-- c_projects.customer_id
CREATE INDEX IF NOT EXISTS ix_c_projects_customer_id ON c_projects ((body #>> '{customer_id}'));

-- c_projects.created_at
CREATE INDEX IF NOT EXISTS ix_c_projects_created_at ON c_projects ((body #>> '{created_at}'));

-- c_project_contacts.project_id
CREATE INDEX IF NOT EXISTS ix_c_project_contacts_project_id ON c_project_contacts ((body #>> '{project_id}'));

-- c_project_documents.project_id
CREATE INDEX IF NOT EXISTS ix_c_project_documents_project_id ON c_project_documents ((body #>> '{project_id}'));

-- c_events.title
CREATE INDEX IF NOT EXISTS ix_c_events_title ON c_events ((body #>> '{title}'));

-- c_events.start_time
CREATE INDEX IF NOT EXISTS ix_c_events_start_time ON c_events ((body #>> '{start_time}'));

-- c_events.lead_id
CREATE INDEX IF NOT EXISTS ix_c_events_lead_id ON c_events ((body #>> '{lead_id}'));

-- c_campaigns.name
CREATE INDEX IF NOT EXISTS ix_c_campaigns_name ON c_campaigns ((body #>> '{name}'));

-- c_social_posts.title
CREATE INDEX IF NOT EXISTS ix_c_social_posts_title ON c_social_posts ((body #>> '{title}'));

-- c_social_posts.status
CREATE INDEX IF NOT EXISTS ix_c_social_posts_status ON c_social_posts ((body #>> '{status}'));

-- c_social_posts.scheduled_at
CREATE INDEX IF NOT EXISTS ix_c_social_posts_scheduled_at ON c_social_posts ((body #>> '{scheduled_at}'));

-- c_email_logs.event
CREATE INDEX IF NOT EXISTS ix_c_email_logs_event ON c_email_logs ((body #>> '{event}'));

-- c_email_logs.created_at
CREATE INDEX IF NOT EXISTS ix_c_email_logs_created_at ON c_email_logs ((body #>> '{created_at}'));

-- c_webhook_logs.event
CREATE INDEX IF NOT EXISTS ix_c_webhook_logs_event ON c_webhook_logs ((body #>> '{event}'));

-- c_webhook_logs.created_at
CREATE INDEX IF NOT EXISTS ix_c_webhook_logs_created_at ON c_webhook_logs ((body #>> '{created_at}'));

-- c_sync_logs.started_at
CREATE INDEX IF NOT EXISTS ix_c_sync_logs_started_at ON c_sync_logs ((body #>> '{started_at}'));

-- c_media.uploaded_at
CREATE INDEX IF NOT EXISTS ix_c_media_uploaded_at ON c_media ((body #>> '{uploaded_at}'));

-- c_media.entity
CREATE INDEX IF NOT EXISTS ix_c_media_entity ON c_media ((body #>> '{entity}'));

-- c_media.brand_id
CREATE INDEX IF NOT EXISTS ix_c_media_brand_id ON c_media ((body #>> '{brand_id}'));

-- c_media.product_id
CREATE INDEX IF NOT EXISTS ix_c_media_product_id ON c_media ((body #>> '{product_id}'));
