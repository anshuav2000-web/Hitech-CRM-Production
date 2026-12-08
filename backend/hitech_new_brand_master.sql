-- ===========================================================================
-- 2. hitech_new_brand_master.sql
--
-- Authoritative source:
--   Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx
--   Active visible tab: Sheet3 (15 unique brands, 13 product categories)
--
-- Behavior:
--   Inserts ONLY the 15 Excel-sourced brands into c_brands (status='active',
--   approved=true) and the 13 Excel product categories into c_product_categories.
--   Uses exact brand spelling from Sheet3.
--   Upserts on brand/category NAME (not doc_id) to handle re-runs cleanly.
-- ===========================================================================

BEGIN;
SET LOCAL lock_timeout = '15s';

-- ---------------------------------------------------------------------------
-- Ensure unique indexes + constraints on name expressions exist (for ON CONFLICT)
-- PostgreSQL requires: CREATE UNIQUE INDEX, then ALTER TABLE ADD CONSTRAINT ... USING INDEX
-- ---------------------------------------------------------------------------

-- c_brands: unique index + constraint on (body #>> '{name}')
DO $brands_name$
BEGIN
    CREATE UNIQUE INDEX IF NOT EXISTS ux_c_brands_name ON c_brands ((body #>> '{name}')) WHERE ((body #>> '{name}') IS NOT NULL);
EXCEPTION WHEN others THEN
    RAISE WARNING 'index ux_c_brands_name not created: %', SQLERRM;
END
$brands_name$;

DO $brands_name_constraint$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint WHERE conname = 'ux_c_brands_name' AND conrelid = 'c_brands'::regclass
    ) THEN
        ALTER TABLE c_brands ADD CONSTRAINT ux_c_brands_name UNIQUE USING INDEX ux_c_brands_name;
    END IF;
EXCEPTION WHEN others THEN
    RAISE WARNING 'constraint ux_c_brands_name not created: %', SQLERRM;
END
$brands_name_constraint$;

-- c_brands: unique index + constraint on (body #>> '{id}')
DO $brands_id$
BEGIN
    CREATE UNIQUE INDEX IF NOT EXISTS ux_c_brands_id ON c_brands ((body #>> '{id}')) WHERE ((body #>> '{id}') IS NOT NULL);
EXCEPTION WHEN others THEN
    RAISE WARNING 'index ux_c_brands_id not created: %', SQLERRM;
END
$brands_id$;

DO $brands_id_constraint$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint WHERE conname = 'ux_c_brands_id' AND conrelid = 'c_brands'::regclass
    ) THEN
        ALTER TABLE c_brands ADD CONSTRAINT ux_c_brands_id UNIQUE USING INDEX ux_c_brands_id;
    END IF;
EXCEPTION WHEN others THEN
    RAISE WARNING 'constraint ux_c_brands_id not created: %', SQLERRM;
END
$brands_id_constraint$;

-- c_product_categories: unique index + constraint on (body #>> '{name}')
DO $pcats_name$
BEGIN
    CREATE UNIQUE INDEX IF NOT EXISTS ux_c_product_categories_name ON c_product_categories ((body #>> '{name}')) WHERE ((body #>> '{name}') IS NOT NULL);
EXCEPTION WHEN others THEN
    RAISE WARNING 'index ux_c_product_categories_name not created: %', SQLERRM;
END
$pcats_name$;

DO $pcats_name_constraint$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint WHERE conname = 'ux_c_product_categories_name' AND conrelid = 'c_product_categories'::regclass
    ) THEN
        ALTER TABLE c_product_categories ADD CONSTRAINT ux_c_product_categories_name UNIQUE USING INDEX ux_c_product_categories_name;
    END IF;
EXCEPTION WHEN others THEN
    RAISE WARNING 'constraint ux_c_product_categories_name not created: %', SQLERRM;
END
$pcats_name_constraint$;

-- c_product_categories: unique index + constraint on (body #>> '{id}')
DO $pcats_id$
BEGIN
    CREATE UNIQUE INDEX IF NOT EXISTS ux_c_product_categories_id ON c_product_categories ((body #>> '{id}')) WHERE ((body #>> '{id}') IS NOT NULL);
EXCEPTION WHEN others THEN
    RAISE WARNING 'index ux_c_product_categories_id not created: %', SQLERRM;
END
$pcats_id$;

DO $pcats_id_constraint$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint WHERE conname = 'ux_c_product_categories_id' AND conrelid = 'c_product_categories'::regclass
    ) THEN
        ALTER TABLE c_product_categories ADD CONSTRAINT ux_c_product_categories_id UNIQUE USING INDEX ux_c_product_categories_id;
    END IF;
EXCEPTION WHEN others THEN
    RAISE WARNING 'constraint ux_c_product_categories_id not created: %', SQLERRM;
END
$pcats_id_constraint$;

-- ---------------------------------------------------------------------------
-- Insert 15 Excel-sourced brands into c_brands (upsert on unique name)
-- ---------------------------------------------------------------------------

-- L-ACOUSTICS
INSERT INTO c_brands (doc_id, body, pub_id, updated_at) VALUES (
  '17ff40e78e1652dab7905bd0',
  $json${"_id":"17ff40e78e1652dab7905bd0","id":"cd7f58d7-168f-519e-8a7e-6c6459a42f78","name":"L-ACOUSTICS","slug":"l-acoustics","official_website":"https://www.l-acoustics.com/","logo_url":null,"logo_media_id":null,"banner_url":null,"banner_media_id":null,"description":null,"country":null,"brand_category":"Audio","product_categories":[],"featured":false,"tags":["audio"],"status":"active","approved":true,"catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb,
  'cd7f58d7-168f-519e-8a7e-6c6459a42f78',
  now()
)
ON CONFLICT ON CONSTRAINT ux_c_brands_name DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

-- DIGICO
INSERT INTO c_brands (doc_id, body, pub_id, updated_at) VALUES (
  'a2a5cd8241195645bd1a66bb',
  $json${"_id":"a2a5cd8241195645bd1a66bb","id":"9d83569d-6d33-556f-a7c0-f079161105b2","name":"DIGICO","slug":"digico","official_website":"https://digico.biz/","logo_url":null,"logo_media_id":null,"banner_url":null,"banner_media_id":null,"description":null,"country":null,"brand_category":"Audio","product_categories":["Digital Mixers"],"featured":false,"tags":["audio"],"status":"active","approved":true,"catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb,
  '9d83569d-6d33-556f-a7c0-f079161105b2',
  now()
)
ON CONFLICT ON CONSTRAINT ux_c_brands_name DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

-- FOURIER AUDIO
INSERT INTO c_brands (doc_id, body, pub_id, updated_at) VALUES (
  '61bdd851803b510eb6a02746',
  $json${"_id":"61bdd851803b510eb6a02746","id":"2ed5b7bc-45d4-51e9-be9a-502eec585a09","name":"FOURIER AUDIO","slug":"fourier-audio","official_website":"https://fourieraudio.com/","logo_url":null,"logo_media_id":null,"banner_url":null,"banner_media_id":null,"description":null,"country":null,"brand_category":"Audio","product_categories":[],"featured":false,"tags":["audio"],"status":"active","approved":true,"catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb,
  '2ed5b7bc-45d4-51e9-be9a-502eec585a09',
  now()
)
ON CONFLICT ON CONSTRAINT ux_c_brands_name DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

-- KLANG
INSERT INTO c_brands (doc_id, body, pub_id, updated_at) VALUES (
  '1bc2c725840b57d6a73cac0c',
  $json${"_id":"1bc2c725840b57d6a73cac0c","id":"7dc80b73-b564-5b2a-b351-2dd11849bf1e","name":"KLANG","slug":"klang","official_website":"https://digico.biz/","logo_url":null,"logo_media_id":null,"banner_url":null,"banner_media_id":null,"description":null,"country":null,"brand_category":"Audio","product_categories":[],"featured":false,"tags":["audio"],"status":"active","approved":true,"catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb,
  '7dc80b73-b564-5b2a-b351-2dd11849bf1e',
  now()
)
ON CONFLICT ON CONSTRAINT ux_c_brands_name DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

-- LUMINEX
INSERT INTO c_brands (doc_id, body, pub_id, updated_at) VALUES (
  'ed7d9f98ea0f5441a10da0fa',
  $json${"_id":"ed7d9f98ea0f5441a10da0fa","id":"f4660d38-d1e2-514b-8ca6-e6acfe05d170","name":"LUMINEX","slug":"luminex","official_website":"https://www.luminex.be/","logo_url":null,"logo_media_id":null,"banner_url":null,"banner_media_id":null,"description":null,"country":null,"brand_category":"Audio","product_categories":[],"featured":false,"tags":["audio"],"status":"active","approved":true,"catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb,
  'f4660d38-d1e2-514b-8ca6-e6acfe05d170',
  now()
)
ON CONFLICT ON CONSTRAINT ux_c_brands_name DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

-- TT+ Audio
INSERT INTO c_brands (doc_id, body, pub_id, updated_at) VALUES (
  '83805a145ecd5fc686a6600a',
  $json${"_id":"83805a145ecd5fc686a6600a","id":"d2f8f2eb-0727-5911-bc4c-9de0de3ba550","name":"TT+ Audio","slug":"tt-audio","official_website":"https://www.ttaudio.com/","logo_url":null,"logo_media_id":null,"banner_url":null,"banner_media_id":null,"description":null,"country":null,"brand_category":"Audio","product_categories":["Live & Touring"],"featured":false,"tags":["audio"],"status":"active","approved":true,"catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb,
  'd2f8f2eb-0727-5911-bc4c-9de0de3ba550',
  now()
)
ON CONFLICT ON CONSTRAINT ux_c_brands_name DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

-- RCF
INSERT INTO c_brands (doc_id, body, pub_id, updated_at) VALUES (
  'ec5040915c4d55698893b8a9',
  $json${"_id":"ec5040915c4d55698893b8a9","id":"bea8e618-1b28-545b-8ef2-262c1ccd8d48","name":"RCF","slug":"rcf","official_website":"https://www.rcf.it/","logo_url":null,"logo_media_id":null,"banner_url":null,"banner_media_id":null,"description":null,"country":null,"brand_category":"Audio","product_categories":["Live & Portable","BMS","BMS (Subwoofers)","BMS (Amplifiers)"],"featured":false,"tags":["audio"],"status":"active","approved":true,"catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb,
  'bea8e618-1b28-545b-8ef2-262c1ccd8d48',
  now()
)
ON CONFLICT ON CONSTRAINT ux_c_brands_name DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

-- RADIAL
INSERT INTO c_brands (doc_id, body, pub_id, updated_at) VALUES (
  '655f300cc1f85f2b999aa260',
  $json${"_id":"655f300cc1f85f2b999aa260","id":"6f05632d-3705-569f-80e3-643008fecf9a","name":"RADIAL","slug":"radial","official_website":"https://www.radialeng.com/","logo_url":null,"logo_media_id":null,"banner_url":null,"banner_media_id":null,"description":null,"country":null,"brand_category":"Audio","product_categories":["DI | Pre-Amps| Interfaces & Accessories"],"featured":false,"tags":["audio"],"status":"active","approved":true,"catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb,
  '6f05632d-3705-569f-80e3-643008fecf9a',
  now()
)
ON CONFLICT ON CONSTRAINT ux_c_brands_name DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

-- SOUND DEVICES
INSERT INTO c_brands (doc_id, body, pub_id, updated_at) VALUES (
  'f0ad062dd90e595ca072878c',
  $json${"_id":"f0ad062dd90e595ca072878c","id":"b1f00b65-5ce1-5a34-befc-482a5561fd7b","name":"SOUND DEVICES","slug":"sound-devices","official_website":"https://www.sounddevices.com/","logo_url":null,"logo_media_id":null,"banner_url":null,"banner_media_id":null,"description":null,"country":null,"brand_category":"Audio","product_categories":["Microphones & Headsets"],"featured":false,"tags":["audio"],"status":"active","approved":true,"catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb,
  'b1f00b65-5ce1-5a34-befc-482a5561fd7b',
  now()
)
ON CONFLICT ON CONSTRAINT ux_c_brands_name DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

-- DPA
INSERT INTO c_brands (doc_id, body, pub_id, updated_at) VALUES (
  '0c857ff4a2a259499a213a22',
  $json${"_id":"0c857ff4a2a259499a213a22","id":"3c92e17f-28f3-500b-98a3-7c9c75728760","name":"DPA","slug":"dpa","official_website":"https://www.dpamicrophones.com/","logo_url":null,"logo_media_id":null,"banner_url":null,"banner_media_id":null,"description":null,"country":null,"brand_category":"Audio","product_categories":["Microphones & Headsets"],"featured":false,"tags":["audio"],"status":"active","approved":true,"catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb,
  '3c92e17f-28f3-500b-98a3-7c9c75728760',
  now()
)
ON CONFLICT ON CONSTRAINT ux_c_brands_name DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

-- JH Audio
INSERT INTO c_brands (doc_id, body, pub_id, updated_at) VALUES (
  '8aa8fc1982d55dfea9500f7c',
  $json${"_id":"8aa8fc1982d55dfea9500f7c","id":"0fed65f0-4cb0-5846-a3ce-11b095d4b2ed","name":"JH Audio","slug":"jh-audio","official_website":"https://jhaudio.com/","logo_url":null,"logo_media_id":null,"banner_url":null,"banner_media_id":null,"description":null,"country":null,"brand_category":"Audio","product_categories":["Headsets & In-Ear Monitoring"],"featured":false,"tags":["audio"],"status":"active","approved":true,"catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb,
  '0fed65f0-4cb0-5846-a3ce-11b095d4b2ed',
  now()
)
ON CONFLICT ON CONSTRAINT ux_c_brands_name DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

-- Wisycom
INSERT INTO c_brands (doc_id, body, pub_id, updated_at) VALUES (
  '01b6456b78ac58ba8755d067',
  $json${"_id":"01b6456b78ac58ba8755d067","id":"8ba7959a-8b7f-5ee5-ac26-6482c7ecde35","name":"Wisycom","slug":"wisycom","official_website":"https://wisycom.com/","logo_url":null,"logo_media_id":null,"banner_url":null,"banner_media_id":null,"description":null,"country":null,"brand_category":"Audio","product_categories":["Microphones & In-Ear Monitoring"],"featured":false,"tags":["audio"],"status":"active","approved":true,"catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb,
  '8ba7959a-8b7f-5ee5-ac26-6482c7ecde35',
  now()
)
ON CONFLICT ON CONSTRAINT ux_c_brands_name DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

-- MA LIGHTING
INSERT INTO c_brands (doc_id, body, pub_id, updated_at) VALUES (
  'da4bf99b0cd554779be9a66e',
  $json${"_id":"da4bf99b0cd554779be9a66e","id":"10e46de9-77ca-55db-a17d-5d8e6e37ff3b","name":"MA LIGHTING","slug":"ma-lighting","official_website":"https://www.malighting.com/","logo_url":null,"logo_media_id":null,"banner_url":null,"banner_media_id":null,"description":null,"country":null,"brand_category":"Lighting","product_categories":["Lighting & Consoles"],"featured":false,"tags":["lighting"],"status":"active","approved":true,"catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb,
  '10e46de9-77ca-55db-a17d-5d8e6e37ff3b',
  now()
)
ON CONFLICT ON CONSTRAINT ux_c_brands_name DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

-- BEAMZ
INSERT INTO c_brands (doc_id, body, pub_id, updated_at) VALUES (
  'a11bf7e062e55a78b4cf1c2a',
  $json${"_id":"a11bf7e062e55a78b4cf1c2a","id":"667c67f1-8bb1-5741-b590-189482ac2729","name":"BEAMZ","slug":"beamz","official_website":"https://www.beamzlighting.com/","logo_url":null,"logo_media_id":null,"banner_url":null,"banner_media_id":null,"description":null,"country":null,"brand_category":"Lighting","product_categories":["Rental Lighting Fixture Range"],"featured":false,"tags":["lighting"],"status":"active","approved":true,"catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb,
  '667c67f1-8bb1-5741-b590-189482ac2729',
  now()
)
ON CONFLICT ON CONSTRAINT ux_c_brands_name DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

-- MADRIX
INSERT INTO c_brands (doc_id, body, pub_id, updated_at) VALUES (
  'fbe10c502a2b5d89820655a4',
  $json${"_id":"fbe10c502a2b5d89820655a4","id":"2d5113ee-60d3-5459-a227-6125bbf63c7a","name":"MADRIX","slug":"madrix","official_website":"https://www.madrix.com/","logo_url":null,"logo_media_id":null,"banner_url":null,"banner_media_id":null,"description":null,"country":null,"brand_category":"Lighting","product_categories":["Lighting Control"],"featured":false,"tags":["lighting"],"status":"active","approved":true,"catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb,
  '2d5113ee-60d3-5459-a227-6125bbf63c7a',
  now()
)
ON CONFLICT ON CONSTRAINT ux_c_brands_name DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

-- ---------------------------------------------------------------------------
-- Insert 13 Excel-sourced product categories into c_product_categories
-- ---------------------------------------------------------------------------
INSERT INTO c_product_categories (doc_id, body, pub_id, updated_at) VALUES (
  '8349a37568105bd1b1489960',
  $json${"_id":"8349a37568105bd1b1489960","id":"b493e672-2768-5564-b825-57f5a785d74f","name":"Digital Mixers","slug":"digital-mixers","parent_id":null,"key_category":"AUDIO","status":"active","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb,
  'b493e672-2768-5564-b825-57f5a785d74f',
  now()
)
ON CONFLICT ON CONSTRAINT ux_c_product_categories_name DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_product_categories (doc_id, body, pub_id, updated_at) VALUES (
  '9790eb41fb195ff691cc3258',
  $json${"_id":"9790eb41fb195ff691cc3258","id":"4fa555c3-2e34-5e1b-be56-cfe7eaef83ff","name":"Live & Touring","slug":"live-touring","parent_id":null,"key_category":"AUDIO","status":"active","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb,
  '4fa555c3-2e34-5e1b-be56-cfe7eaef83ff',
  now()
)
ON CONFLICT ON CONSTRAINT ux_c_product_categories_name DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_product_categories (doc_id, body, pub_id, updated_at) VALUES (
  '0b9f0c518c4d5c42be2bf7b9',
  $json${"_id":"0b9f0c518c4d5c42be2bf7b9","id":"b927efd3-0df2-5ece-89e8-bf936eb624df","name":"Live & Portable","slug":"live-portable","parent_id":null,"key_category":"AUDIO","status":"active","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb,
  'b927efd3-0df2-5ece-89e8-bf936eb624df',
  now()
)
ON CONFLICT ON CONSTRAINT ux_c_product_categories_name DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_product_categories (doc_id, body, pub_id, updated_at) VALUES (
  '9375066783b852c88abcf138',
  $json${"_id":"9375066783b852c88abcf138","id":"3ddf5538-9c1a-5f38-9d93-317d73a66245","name":"BMS","slug":"bms","parent_id":null,"key_category":"AUDIO","status":"active","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb,
  '3ddf5538-9c1a-5f38-9d93-317d73a66245',
  now()
)
ON CONFLICT ON CONSTRAINT ux_c_product_categories_name DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_product_categories (doc_id, body, pub_id, updated_at) VALUES (
  '03e4cd7fa5165dae9881b198',
  $json${"_id":"03e4cd7fa5165dae9881b198","id":"17cd06b0-d39e-58e9-9407-8ad80e97c7a0","name":"BMS (Subwoofers)","slug":"bms-subwoofers","parent_id":null,"key_category":"AUDIO","status":"active","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb,
  '17cd06b0-d39e-58e9-9407-8ad80e97c7a0',
  now()
)
ON CONFLICT ON CONSTRAINT ux_c_product_categories_name DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_product_categories (doc_id, body, pub_id, updated_at) VALUES (
  '21db0c2dd4c05ac990aef4b7',
  $json${"_id":"21db0c2dd4c05ac990aef4b7","id":"9d58755e-c9d1-509e-826b-f4073e4dc352","name":"BMS (Amplifiers)","slug":"bms-amplifiers","parent_id":null,"key_category":"AUDIO","status":"active","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb,
  '9d58755e-c9d1-509e-826b-f4073e4dc352',
  now()
)
ON CONFLICT ON CONSTRAINT ux_c_product_categories_name DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_product_categories (doc_id, body, pub_id, updated_at) VALUES (
  '835dbbd6d1de5f1eb9ae527e',
  $json${"_id":"835dbbd6d1de5f1eb9ae527e","id":"3ef3d5c3-b971-51c2-9dc1-4c582ec4c2cd","name":"DI | Pre-Amps| Interfaces & Accessories","slug":"di-pre-amps-interfaces-accessories","parent_id":null,"key_category":"AUDIO","status":"active","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb,
  '3ef3d5c3-b971-51c2-9dc1-4c582ec4c2cd',
  now()
)
ON CONFLICT ON CONSTRAINT ux_c_product_categories_name DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_product_categories (doc_id, body, pub_id, updated_at) VALUES (
  '38f4d566a60254d380abe9e0',
  $json${"_id":"38f4d566a60254d380abe9e0","id":"481fbcb6-e849-5dd6-a632-e28c4ea22dc4","name":"Microphones & Headsets","slug":"microphones-headsets","parent_id":null,"key_category":"AUDIO","status":"active","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb,
  '481fbcb6-e849-5dd6-a632-e28c4ea22dc4',
  now()
)
ON CONFLICT ON CONSTRAINT ux_c_product_categories_name DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_product_categories (doc_id, body, pub_id, updated_at) VALUES (
  '5061d91aca4655e8ba0939a1',
  $json${"_id":"5061d91aca4655e8ba0939a1","id":"561f2ed1-7a9d-5d9d-a69c-2fa15cfb92c3","name":"Headsets & In-Ear Monitoring","slug":"headsets-in-ear-monitoring","parent_id":null,"key_category":"AUDIO","status":"active","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb,
  '561f2ed1-7a9d-5d9d-a69c-2fa15cfb92c3',
  now()
)
ON CONFLICT ON CONSTRAINT ux_c_product_categories_name DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_product_categories (doc_id, body, pub_id, updated_at) VALUES (
  '0f220061d04e59f38b2dea13',
  $json${"_id":"0f220061d04e59f38b2dea13","id":"0afadaf3-c45b-517a-a153-7c22b8d888c5","name":"Microphones & In-Ear Monitoring","slug":"microphones-in-ear-monitoring","parent_id":null,"key_category":"AUDIO","status":"active","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb,
  '0afadaf3-c45b-517a-a153-7c22b8d888c5',
  now()
)
ON CONFLICT ON CONSTRAINT ux_c_product_categories_name DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_product_categories (doc_id, body, pub_id, updated_at) VALUES (
  '9a50fb7f8dc3534bab9e7488',
  $json${"_id":"9a50fb7f8dc3534bab9e7488","id":"67d7318b-f73a-5633-ab40-e1347095385a","name":"Lighting & Consoles","slug":"lighting-consoles","parent_id":null,"key_category":"LIGHTING","status":"active","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb,
  '67d7318b-f73a-5633-ab40-e1347095385a',
  now()
)
ON CONFLICT ON CONSTRAINT ux_c_product_categories_name DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_product_categories (doc_id, body, pub_id, updated_at) VALUES (
  '0bb0707acf875431a17dc3ea',
  $json${"_id":"0bb0707acf875431a17dc3ea","id":"88068b7c-735e-5c35-b934-6c7d2bec1ae9","name":"Rental Lighting Fixture Range","slug":"rental-lighting-fixture-range","parent_id":null,"key_category":"LIGHTING","status":"active","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb,
  '88068b7c-735e-5c35-b934-6c7d2bec1ae9',
  now()
)
ON CONFLICT ON CONSTRAINT ux_c_product_categories_name DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_product_categories (doc_id, body, pub_id, updated_at) VALUES (
  'c9bd287e95f8506aa4687233',
  $json${"_id":"c9bd287e95f8506aa4687233","id":"d3329791-e198-5e4d-997f-ff5a02add3f0","name":"Lighting Control","slug":"lighting-control","parent_id":null,"key_category":"LIGHTING","status":"active","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb,
  'd3329791-e198-5e4d-997f-ff5a02add3f0',
  now()
)
ON CONFLICT ON CONSTRAINT ux_c_product_categories_name DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

COMMIT;
