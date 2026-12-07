-- ---------------------------------------------------------------------
-- Tables
-- ---------------------------------------------------------------------

-- users
CREATE TABLE IF NOT EXISTS c_users (
    doc_id     text PRIMARY KEY,
    body       jsonb NOT NULL,
    pub_id     text,
    updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_c_users_pub_id ON c_users (pub_id);
CREATE INDEX IF NOT EXISTS ix_c_users_body ON c_users USING gin (body jsonb_path_ops);
CREATE INDEX IF NOT EXISTS ix_c_users_updated_at ON c_users (updated_at);


-- roles
CREATE TABLE IF NOT EXISTS c_roles (
    doc_id     text PRIMARY KEY,
    body       jsonb NOT NULL,
    pub_id     text,
    updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_c_roles_pub_id ON c_roles (pub_id);
CREATE INDEX IF NOT EXISTS ix_c_roles_body ON c_roles USING gin (body jsonb_path_ops);
CREATE INDEX IF NOT EXISTS ix_c_roles_updated_at ON c_roles (updated_at);


-- schema_migrations
CREATE TABLE IF NOT EXISTS c_schema_migrations (
    doc_id     text PRIMARY KEY,
    body       jsonb NOT NULL,
    pub_id     text,
    updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_c_schema_migrations_pub_id ON c_schema_migrations (pub_id);
CREATE INDEX IF NOT EXISTS ix_c_schema_migrations_body ON c_schema_migrations USING gin (body jsonb_path_ops);
CREATE INDEX IF NOT EXISTS ix_c_schema_migrations_updated_at ON c_schema_migrations (updated_at);


-- schema_migration_lock
CREATE TABLE IF NOT EXISTS c_schema_migration_lock (
    doc_id     text PRIMARY KEY,
    body       jsonb NOT NULL,
    pub_id     text,
    updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_c_schema_migration_lock_pub_id ON c_schema_migration_lock (pub_id);
CREATE INDEX IF NOT EXISTS ix_c_schema_migration_lock_body ON c_schema_migration_lock USING gin (body jsonb_path_ops);
CREATE INDEX IF NOT EXISTS ix_c_schema_migration_lock_updated_at ON c_schema_migration_lock (updated_at);


-- settings
CREATE TABLE IF NOT EXISTS c_settings (
    doc_id     text PRIMARY KEY,
    body       jsonb NOT NULL,
    pub_id     text,
    updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_c_settings_pub_id ON c_settings (pub_id);
CREATE INDEX IF NOT EXISTS ix_c_settings_body ON c_settings USING gin (body jsonb_path_ops);
CREATE INDEX IF NOT EXISTS ix_c_settings_updated_at ON c_settings (updated_at);


-- crm_config_sets
CREATE TABLE IF NOT EXISTS c_crm_config_sets (
    doc_id     text PRIMARY KEY,
    body       jsonb NOT NULL,
    pub_id     text,
    updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_c_crm_config_sets_pub_id ON c_crm_config_sets (pub_id);
CREATE INDEX IF NOT EXISTS ix_c_crm_config_sets_body ON c_crm_config_sets USING gin (body jsonb_path_ops);
CREATE INDEX IF NOT EXISTS ix_c_crm_config_sets_updated_at ON c_crm_config_sets (updated_at);


-- sidebar_layouts
CREATE TABLE IF NOT EXISTS c_sidebar_layouts (
    doc_id     text PRIMARY KEY,
    body       jsonb NOT NULL,
    pub_id     text,
    updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_c_sidebar_layouts_pub_id ON c_sidebar_layouts (pub_id);
CREATE INDEX IF NOT EXISTS ix_c_sidebar_layouts_body ON c_sidebar_layouts USING gin (body jsonb_path_ops);
CREATE INDEX IF NOT EXISTS ix_c_sidebar_layouts_updated_at ON c_sidebar_layouts (updated_at);


-- dashboard_layouts
CREATE TABLE IF NOT EXISTS c_dashboard_layouts (
    doc_id     text PRIMARY KEY,
    body       jsonb NOT NULL,
    pub_id     text,
    updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_c_dashboard_layouts_pub_id ON c_dashboard_layouts (pub_id);
CREATE INDEX IF NOT EXISTS ix_c_dashboard_layouts_body ON c_dashboard_layouts USING gin (body jsonb_path_ops);
CREATE INDEX IF NOT EXISTS ix_c_dashboard_layouts_updated_at ON c_dashboard_layouts (updated_at);


-- audit_logs
CREATE TABLE IF NOT EXISTS c_audit_logs (
    doc_id     text PRIMARY KEY,
    body       jsonb NOT NULL,
    pub_id     text,
    updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_c_audit_logs_pub_id ON c_audit_logs (pub_id);
CREATE INDEX IF NOT EXISTS ix_c_audit_logs_body ON c_audit_logs USING gin (body jsonb_path_ops);
CREATE INDEX IF NOT EXISTS ix_c_audit_logs_updated_at ON c_audit_logs (updated_at);


-- activity_logs
CREATE TABLE IF NOT EXISTS c_activity_logs (
    doc_id     text PRIMARY KEY,
    body       jsonb NOT NULL,
    pub_id     text,
    updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_c_activity_logs_pub_id ON c_activity_logs (pub_id);
CREATE INDEX IF NOT EXISTS ix_c_activity_logs_body ON c_activity_logs USING gin (body jsonb_path_ops);
CREATE INDEX IF NOT EXISTS ix_c_activity_logs_updated_at ON c_activity_logs (updated_at);


-- notification_rules
CREATE TABLE IF NOT EXISTS c_notification_rules (
    doc_id     text PRIMARY KEY,
    body       jsonb NOT NULL,
    pub_id     text,
    updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_c_notification_rules_pub_id ON c_notification_rules (pub_id);
CREATE INDEX IF NOT EXISTS ix_c_notification_rules_body ON c_notification_rules USING gin (body jsonb_path_ops);
CREATE INDEX IF NOT EXISTS ix_c_notification_rules_updated_at ON c_notification_rules (updated_at);


-- leads
CREATE TABLE IF NOT EXISTS c_leads (
    doc_id     text PRIMARY KEY,
    body       jsonb NOT NULL,
    pub_id     text,
    updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_c_leads_pub_id ON c_leads (pub_id);
CREATE INDEX IF NOT EXISTS ix_c_leads_body ON c_leads USING gin (body jsonb_path_ops);
CREATE INDEX IF NOT EXISTS ix_c_leads_updated_at ON c_leads (updated_at);


-- lost_leads
CREATE TABLE IF NOT EXISTS c_lost_leads (
    doc_id     text PRIMARY KEY,
    body       jsonb NOT NULL,
    pub_id     text,
    updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_c_lost_leads_pub_id ON c_lost_leads (pub_id);
CREATE INDEX IF NOT EXISTS ix_c_lost_leads_body ON c_lost_leads USING gin (body jsonb_path_ops);
CREATE INDEX IF NOT EXISTS ix_c_lost_leads_updated_at ON c_lost_leads (updated_at);


-- lead_qualifications
CREATE TABLE IF NOT EXISTS c_lead_qualifications (
    doc_id     text PRIMARY KEY,
    body       jsonb NOT NULL,
    pub_id     text,
    updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_c_lead_qualifications_pub_id ON c_lead_qualifications (pub_id);
CREATE INDEX IF NOT EXISTS ix_c_lead_qualifications_body ON c_lead_qualifications USING gin (body jsonb_path_ops);
CREATE INDEX IF NOT EXISTS ix_c_lead_qualifications_updated_at ON c_lead_qualifications (updated_at);


-- activities
CREATE TABLE IF NOT EXISTS c_activities (
    doc_id     text PRIMARY KEY,
    body       jsonb NOT NULL,
    pub_id     text,
    updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_c_activities_pub_id ON c_activities (pub_id);
CREATE INDEX IF NOT EXISTS ix_c_activities_body ON c_activities USING gin (body jsonb_path_ops);
CREATE INDEX IF NOT EXISTS ix_c_activities_updated_at ON c_activities (updated_at);


-- follow_ups
CREATE TABLE IF NOT EXISTS c_follow_ups (
    doc_id     text PRIMARY KEY,
    body       jsonb NOT NULL,
    pub_id     text,
    updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_c_follow_ups_pub_id ON c_follow_ups (pub_id);
CREATE INDEX IF NOT EXISTS ix_c_follow_ups_body ON c_follow_ups USING gin (body jsonb_path_ops);
CREATE INDEX IF NOT EXISTS ix_c_follow_ups_updated_at ON c_follow_ups (updated_at);


-- negotiations
CREATE TABLE IF NOT EXISTS c_negotiations (
    doc_id     text PRIMARY KEY,
    body       jsonb NOT NULL,
    pub_id     text,
    updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_c_negotiations_pub_id ON c_negotiations (pub_id);
CREATE INDEX IF NOT EXISTS ix_c_negotiations_body ON c_negotiations USING gin (body jsonb_path_ops);
CREATE INDEX IF NOT EXISTS ix_c_negotiations_updated_at ON c_negotiations (updated_at);


-- requirement_discussions
CREATE TABLE IF NOT EXISTS c_requirement_discussions (
    doc_id     text PRIMARY KEY,
    body       jsonb NOT NULL,
    pub_id     text,
    updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_c_requirement_discussions_pub_id ON c_requirement_discussions (pub_id);
CREATE INDEX IF NOT EXISTS ix_c_requirement_discussions_body ON c_requirement_discussions USING gin (body jsonb_path_ops);
CREATE INDEX IF NOT EXISTS ix_c_requirement_discussions_updated_at ON c_requirement_discussions (updated_at);


-- contact_attempts
CREATE TABLE IF NOT EXISTS c_contact_attempts (
    doc_id     text PRIMARY KEY,
    body       jsonb NOT NULL,
    pub_id     text,
    updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_c_contact_attempts_pub_id ON c_contact_attempts (pub_id);
CREATE INDEX IF NOT EXISTS ix_c_contact_attempts_body ON c_contact_attempts USING gin (body jsonb_path_ops);
CREATE INDEX IF NOT EXISTS ix_c_contact_attempts_updated_at ON c_contact_attempts (updated_at);


-- sales_targets
CREATE TABLE IF NOT EXISTS c_sales_targets (
    doc_id     text PRIMARY KEY,
    body       jsonb NOT NULL,
    pub_id     text,
    updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_c_sales_targets_pub_id ON c_sales_targets (pub_id);
CREATE INDEX IF NOT EXISTS ix_c_sales_targets_body ON c_sales_targets USING gin (body jsonb_path_ops);
CREATE INDEX IF NOT EXISTS ix_c_sales_targets_updated_at ON c_sales_targets (updated_at);


-- notifications
CREATE TABLE IF NOT EXISTS c_notifications (
    doc_id     text PRIMARY KEY,
    body       jsonb NOT NULL,
    pub_id     text,
    updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_c_notifications_pub_id ON c_notifications (pub_id);
CREATE INDEX IF NOT EXISTS ix_c_notifications_body ON c_notifications USING gin (body jsonb_path_ops);
CREATE INDEX IF NOT EXISTS ix_c_notifications_updated_at ON c_notifications (updated_at);


-- tasks
CREATE TABLE IF NOT EXISTS c_tasks (
    doc_id     text PRIMARY KEY,
    body       jsonb NOT NULL,
    pub_id     text,
    updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_c_tasks_pub_id ON c_tasks (pub_id);
CREATE INDEX IF NOT EXISTS ix_c_tasks_body ON c_tasks USING gin (body jsonb_path_ops);
CREATE INDEX IF NOT EXISTS ix_c_tasks_updated_at ON c_tasks (updated_at);


-- customers
CREATE TABLE IF NOT EXISTS c_customers (
    doc_id     text PRIMARY KEY,
    body       jsonb NOT NULL,
    pub_id     text,
    updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_c_customers_pub_id ON c_customers (pub_id);
CREATE INDEX IF NOT EXISTS ix_c_customers_body ON c_customers USING gin (body jsonb_path_ops);
CREATE INDEX IF NOT EXISTS ix_c_customers_updated_at ON c_customers (updated_at);


-- contacts
CREATE TABLE IF NOT EXISTS c_contacts (
    doc_id     text PRIMARY KEY,
    body       jsonb NOT NULL,
    pub_id     text,
    updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_c_contacts_pub_id ON c_contacts (pub_id);
CREATE INDEX IF NOT EXISTS ix_c_contacts_body ON c_contacts USING gin (body jsonb_path_ops);
CREATE INDEX IF NOT EXISTS ix_c_contacts_updated_at ON c_contacts (updated_at);


-- project_contacts
CREATE TABLE IF NOT EXISTS c_project_contacts (
    doc_id     text PRIMARY KEY,
    body       jsonb NOT NULL,
    pub_id     text,
    updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_c_project_contacts_pub_id ON c_project_contacts (pub_id);
CREATE INDEX IF NOT EXISTS ix_c_project_contacts_body ON c_project_contacts USING gin (body jsonb_path_ops);
CREATE INDEX IF NOT EXISTS ix_c_project_contacts_updated_at ON c_project_contacts (updated_at);


-- products
CREATE TABLE IF NOT EXISTS c_products (
    doc_id     text PRIMARY KEY,
    body       jsonb NOT NULL,
    pub_id     text,
    updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_c_products_pub_id ON c_products (pub_id);
CREATE INDEX IF NOT EXISTS ix_c_products_body ON c_products USING gin (body jsonb_path_ops);
CREATE INDEX IF NOT EXISTS ix_c_products_updated_at ON c_products (updated_at);


-- brands
CREATE TABLE IF NOT EXISTS c_brands (
    doc_id     text PRIMARY KEY,
    body       jsonb NOT NULL,
    pub_id     text,
    updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_c_brands_pub_id ON c_brands (pub_id);
CREATE INDEX IF NOT EXISTS ix_c_brands_body ON c_brands USING gin (body jsonb_path_ops);
CREATE INDEX IF NOT EXISTS ix_c_brands_updated_at ON c_brands (updated_at);


-- product_categories
CREATE TABLE IF NOT EXISTS c_product_categories (
    doc_id     text PRIMARY KEY,
    body       jsonb NOT NULL,
    pub_id     text,
    updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_c_product_categories_pub_id ON c_product_categories (pub_id);
CREATE INDEX IF NOT EXISTS ix_c_product_categories_body ON c_product_categories USING gin (body jsonb_path_ops);
CREATE INDEX IF NOT EXISTS ix_c_product_categories_updated_at ON c_product_categories (updated_at);


-- product_attributes
CREATE TABLE IF NOT EXISTS c_product_attributes (
    doc_id     text PRIMARY KEY,
    body       jsonb NOT NULL,
    pub_id     text,
    updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_c_product_attributes_pub_id ON c_product_attributes (pub_id);
CREATE INDEX IF NOT EXISTS ix_c_product_attributes_body ON c_product_attributes USING gin (body jsonb_path_ops);
CREATE INDEX IF NOT EXISTS ix_c_product_attributes_updated_at ON c_product_attributes (updated_at);


-- packages
CREATE TABLE IF NOT EXISTS c_packages (
    doc_id     text PRIMARY KEY,
    body       jsonb NOT NULL,
    pub_id     text,
    updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_c_packages_pub_id ON c_packages (pub_id);
CREATE INDEX IF NOT EXISTS ix_c_packages_body ON c_packages USING gin (body jsonb_path_ops);
CREATE INDEX IF NOT EXISTS ix_c_packages_updated_at ON c_packages (updated_at);


-- inventory
CREATE TABLE IF NOT EXISTS c_inventory (
    doc_id     text PRIMARY KEY,
    body       jsonb NOT NULL,
    pub_id     text,
    updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_c_inventory_pub_id ON c_inventory (pub_id);
CREATE INDEX IF NOT EXISTS ix_c_inventory_body ON c_inventory USING gin (body jsonb_path_ops);
CREATE INDEX IF NOT EXISTS ix_c_inventory_updated_at ON c_inventory (updated_at);


-- amcs
CREATE TABLE IF NOT EXISTS c_amcs (
    doc_id     text PRIMARY KEY,
    body       jsonb NOT NULL,
    pub_id     text,
    updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_c_amcs_pub_id ON c_amcs (pub_id);
CREATE INDEX IF NOT EXISTS ix_c_amcs_body ON c_amcs USING gin (body jsonb_path_ops);
CREATE INDEX IF NOT EXISTS ix_c_amcs_updated_at ON c_amcs (updated_at);


-- quotations
CREATE TABLE IF NOT EXISTS c_quotations (
    doc_id     text PRIMARY KEY,
    body       jsonb NOT NULL,
    pub_id     text,
    updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_c_quotations_pub_id ON c_quotations (pub_id);
CREATE INDEX IF NOT EXISTS ix_c_quotations_body ON c_quotations USING gin (body jsonb_path_ops);
CREATE INDEX IF NOT EXISTS ix_c_quotations_updated_at ON c_quotations (updated_at);


-- purchase_orders
CREATE TABLE IF NOT EXISTS c_purchase_orders (
    doc_id     text PRIMARY KEY,
    body       jsonb NOT NULL,
    pub_id     text,
    updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_c_purchase_orders_pub_id ON c_purchase_orders (pub_id);
CREATE INDEX IF NOT EXISTS ix_c_purchase_orders_body ON c_purchase_orders USING gin (body jsonb_path_ops);
CREATE INDEX IF NOT EXISTS ix_c_purchase_orders_updated_at ON c_purchase_orders (updated_at);


-- boqs
CREATE TABLE IF NOT EXISTS c_boqs (
    doc_id     text PRIMARY KEY,
    body       jsonb NOT NULL,
    pub_id     text,
    updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_c_boqs_pub_id ON c_boqs (pub_id);
CREATE INDEX IF NOT EXISTS ix_c_boqs_body ON c_boqs USING gin (body jsonb_path_ops);
CREATE INDEX IF NOT EXISTS ix_c_boqs_updated_at ON c_boqs (updated_at);


-- work_orders
CREATE TABLE IF NOT EXISTS c_work_orders (
    doc_id     text PRIMARY KEY,
    body       jsonb NOT NULL,
    pub_id     text,
    updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_c_work_orders_pub_id ON c_work_orders (pub_id);
CREATE INDEX IF NOT EXISTS ix_c_work_orders_body ON c_work_orders USING gin (body jsonb_path_ops);
CREATE INDEX IF NOT EXISTS ix_c_work_orders_updated_at ON c_work_orders (updated_at);


-- shipments
CREATE TABLE IF NOT EXISTS c_shipments (
    doc_id     text PRIMARY KEY,
    body       jsonb NOT NULL,
    pub_id     text,
    updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_c_shipments_pub_id ON c_shipments (pub_id);
CREATE INDEX IF NOT EXISTS ix_c_shipments_body ON c_shipments USING gin (body jsonb_path_ops);
CREATE INDEX IF NOT EXISTS ix_c_shipments_updated_at ON c_shipments (updated_at);


-- bookings
CREATE TABLE IF NOT EXISTS c_bookings (
    doc_id     text PRIMARY KEY,
    body       jsonb NOT NULL,
    pub_id     text,
    updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_c_bookings_pub_id ON c_bookings (pub_id);
CREATE INDEX IF NOT EXISTS ix_c_bookings_body ON c_bookings USING gin (body jsonb_path_ops);
CREATE INDEX IF NOT EXISTS ix_c_bookings_updated_at ON c_bookings (updated_at);


-- design_tasks
CREATE TABLE IF NOT EXISTS c_design_tasks (
    doc_id     text PRIMARY KEY,
    body       jsonb NOT NULL,
    pub_id     text,
    updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_c_design_tasks_pub_id ON c_design_tasks (pub_id);
CREATE INDEX IF NOT EXISTS ix_c_design_tasks_body ON c_design_tasks USING gin (body jsonb_path_ops);
CREATE INDEX IF NOT EXISTS ix_c_design_tasks_updated_at ON c_design_tasks (updated_at);


-- accounting
CREATE TABLE IF NOT EXISTS c_accounting (
    doc_id     text PRIMARY KEY,
    body       jsonb NOT NULL,
    pub_id     text,
    updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_c_accounting_pub_id ON c_accounting (pub_id);
CREATE INDEX IF NOT EXISTS ix_c_accounting_body ON c_accounting USING gin (body jsonb_path_ops);
CREATE INDEX IF NOT EXISTS ix_c_accounting_updated_at ON c_accounting (updated_at);


-- invoices
CREATE TABLE IF NOT EXISTS c_invoices (
    doc_id     text PRIMARY KEY,
    body       jsonb NOT NULL,
    pub_id     text,
    updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_c_invoices_pub_id ON c_invoices (pub_id);
CREATE INDEX IF NOT EXISTS ix_c_invoices_body ON c_invoices USING gin (body jsonb_path_ops);
CREATE INDEX IF NOT EXISTS ix_c_invoices_updated_at ON c_invoices (updated_at);


-- projects
CREATE TABLE IF NOT EXISTS c_projects (
    doc_id     text PRIMARY KEY,
    body       jsonb NOT NULL,
    pub_id     text,
    updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_c_projects_pub_id ON c_projects (pub_id);
CREATE INDEX IF NOT EXISTS ix_c_projects_body ON c_projects USING gin (body jsonb_path_ops);
CREATE INDEX IF NOT EXISTS ix_c_projects_updated_at ON c_projects (updated_at);


-- project_documents
CREATE TABLE IF NOT EXISTS c_project_documents (
    doc_id     text PRIMARY KEY,
    body       jsonb NOT NULL,
    pub_id     text,
    updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_c_project_documents_pub_id ON c_project_documents (pub_id);
CREATE INDEX IF NOT EXISTS ix_c_project_documents_body ON c_project_documents USING gin (body jsonb_path_ops);
CREATE INDEX IF NOT EXISTS ix_c_project_documents_updated_at ON c_project_documents (updated_at);


-- reports
CREATE TABLE IF NOT EXISTS c_reports (
    doc_id     text PRIMARY KEY,
    body       jsonb NOT NULL,
    pub_id     text,
    updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_c_reports_pub_id ON c_reports (pub_id);
CREATE INDEX IF NOT EXISTS ix_c_reports_body ON c_reports USING gin (body jsonb_path_ops);
CREATE INDEX IF NOT EXISTS ix_c_reports_updated_at ON c_reports (updated_at);


-- module_records
CREATE TABLE IF NOT EXISTS c_module_records (
    doc_id     text PRIMARY KEY,
    body       jsonb NOT NULL,
    pub_id     text,
    updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_c_module_records_pub_id ON c_module_records (pub_id);
CREATE INDEX IF NOT EXISTS ix_c_module_records_body ON c_module_records USING gin (body jsonb_path_ops);
CREATE INDEX IF NOT EXISTS ix_c_module_records_updated_at ON c_module_records (updated_at);


-- portal_access
CREATE TABLE IF NOT EXISTS c_portal_access (
    doc_id     text PRIMARY KEY,
    body       jsonb NOT NULL,
    pub_id     text,
    updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_c_portal_access_pub_id ON c_portal_access (pub_id);
CREATE INDEX IF NOT EXISTS ix_c_portal_access_body ON c_portal_access USING gin (body jsonb_path_ops);
CREATE INDEX IF NOT EXISTS ix_c_portal_access_updated_at ON c_portal_access (updated_at);


-- suppliers
CREATE TABLE IF NOT EXISTS c_suppliers (
    doc_id     text PRIMARY KEY,
    body       jsonb NOT NULL,
    pub_id     text,
    updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_c_suppliers_pub_id ON c_suppliers (pub_id);
CREATE INDEX IF NOT EXISTS ix_c_suppliers_body ON c_suppliers USING gin (body jsonb_path_ops);
CREATE INDEX IF NOT EXISTS ix_c_suppliers_updated_at ON c_suppliers (updated_at);


-- brand_requests
CREATE TABLE IF NOT EXISTS c_brand_requests (
    doc_id     text PRIMARY KEY,
    body       jsonb NOT NULL,
    pub_id     text,
    updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_c_brand_requests_pub_id ON c_brand_requests (pub_id);
CREATE INDEX IF NOT EXISTS ix_c_brand_requests_body ON c_brand_requests USING gin (body jsonb_path_ops);
CREATE INDEX IF NOT EXISTS ix_c_brand_requests_updated_at ON c_brand_requests (updated_at);


-- email_logs
CREATE TABLE IF NOT EXISTS c_email_logs (
    doc_id     text PRIMARY KEY,
    body       jsonb NOT NULL,
    pub_id     text,
    updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_c_email_logs_pub_id ON c_email_logs (pub_id);
CREATE INDEX IF NOT EXISTS ix_c_email_logs_body ON c_email_logs USING gin (body jsonb_path_ops);
CREATE INDEX IF NOT EXISTS ix_c_email_logs_updated_at ON c_email_logs (updated_at);


-- webhook_settings
CREATE TABLE IF NOT EXISTS c_webhook_settings (
    doc_id     text PRIMARY KEY,
    body       jsonb NOT NULL,
    pub_id     text,
    updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_c_webhook_settings_pub_id ON c_webhook_settings (pub_id);
CREATE INDEX IF NOT EXISTS ix_c_webhook_settings_body ON c_webhook_settings USING gin (body jsonb_path_ops);
CREATE INDEX IF NOT EXISTS ix_c_webhook_settings_updated_at ON c_webhook_settings (updated_at);


-- webhook_logs
CREATE TABLE IF NOT EXISTS c_webhook_logs (
    doc_id     text PRIMARY KEY,
    body       jsonb NOT NULL,
    pub_id     text,
    updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_c_webhook_logs_pub_id ON c_webhook_logs (pub_id);
CREATE INDEX IF NOT EXISTS ix_c_webhook_logs_body ON c_webhook_logs USING gin (body jsonb_path_ops);
CREATE INDEX IF NOT EXISTS ix_c_webhook_logs_updated_at ON c_webhook_logs (updated_at);


-- resend_settings
CREATE TABLE IF NOT EXISTS c_resend_settings (
    doc_id     text PRIMARY KEY,
    body       jsonb NOT NULL,
    pub_id     text,
    updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_c_resend_settings_pub_id ON c_resend_settings (pub_id);
CREATE INDEX IF NOT EXISTS ix_c_resend_settings_body ON c_resend_settings USING gin (body jsonb_path_ops);
CREATE INDEX IF NOT EXISTS ix_c_resend_settings_updated_at ON c_resend_settings (updated_at);


-- meta_settings
CREATE TABLE IF NOT EXISTS c_meta_settings (
    doc_id     text PRIMARY KEY,
    body       jsonb NOT NULL,
    pub_id     text,
    updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_c_meta_settings_pub_id ON c_meta_settings (pub_id);
CREATE INDEX IF NOT EXISTS ix_c_meta_settings_body ON c_meta_settings USING gin (body jsonb_path_ops);
CREATE INDEX IF NOT EXISTS ix_c_meta_settings_updated_at ON c_meta_settings (updated_at);


-- tally_settings
CREATE TABLE IF NOT EXISTS c_tally_settings (
    doc_id     text PRIMARY KEY,
    body       jsonb NOT NULL,
    pub_id     text,
    updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_c_tally_settings_pub_id ON c_tally_settings (pub_id);
CREATE INDEX IF NOT EXISTS ix_c_tally_settings_body ON c_tally_settings USING gin (body jsonb_path_ops);
CREATE INDEX IF NOT EXISTS ix_c_tally_settings_updated_at ON c_tally_settings (updated_at);


-- sync_logs
CREATE TABLE IF NOT EXISTS c_sync_logs (
    doc_id     text PRIMARY KEY,
    body       jsonb NOT NULL,
    pub_id     text,
    updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_c_sync_logs_pub_id ON c_sync_logs (pub_id);
CREATE INDEX IF NOT EXISTS ix_c_sync_logs_body ON c_sync_logs USING gin (body jsonb_path_ops);
CREATE INDEX IF NOT EXISTS ix_c_sync_logs_updated_at ON c_sync_logs (updated_at);


-- events
CREATE TABLE IF NOT EXISTS c_events (
    doc_id     text PRIMARY KEY,
    body       jsonb NOT NULL,
    pub_id     text,
    updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_c_events_pub_id ON c_events (pub_id);
CREATE INDEX IF NOT EXISTS ix_c_events_body ON c_events USING gin (body jsonb_path_ops);
CREATE INDEX IF NOT EXISTS ix_c_events_updated_at ON c_events (updated_at);


-- campaigns
CREATE TABLE IF NOT EXISTS c_campaigns (
    doc_id     text PRIMARY KEY,
    body       jsonb NOT NULL,
    pub_id     text,
    updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_c_campaigns_pub_id ON c_campaigns (pub_id);
CREATE INDEX IF NOT EXISTS ix_c_campaigns_body ON c_campaigns USING gin (body jsonb_path_ops);
CREATE INDEX IF NOT EXISTS ix_c_campaigns_updated_at ON c_campaigns (updated_at);


-- social_posts
CREATE TABLE IF NOT EXISTS c_social_posts (
    doc_id     text PRIMARY KEY,
    body       jsonb NOT NULL,
    pub_id     text,
    updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_c_social_posts_pub_id ON c_social_posts (pub_id);
CREATE INDEX IF NOT EXISTS ix_c_social_posts_body ON c_social_posts USING gin (body jsonb_path_ops);
CREATE INDEX IF NOT EXISTS ix_c_social_posts_updated_at ON c_social_posts (updated_at);


-- media
CREATE TABLE IF NOT EXISTS c_media (
    doc_id     text PRIMARY KEY,
    body       jsonb NOT NULL,
    pub_id     text,
    updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_c_media_pub_id ON c_media (pub_id);
CREATE INDEX IF NOT EXISTS ix_c_media_body ON c_media USING gin (body jsonb_path_ops);
CREATE INDEX IF NOT EXISTS ix_c_media_updated_at ON c_media (updated_at);
