-- ===========================================================================
-- Insert missing brands required by hitech_new_product_catalog.sql
-- Run this BEFORE running hitech_new_product_catalog.sql
-- ===========================================================================

BEGIN;

-- BEAMZ
INSERT INTO c_brands (doc_id, body, pub_id) VALUES
(
    'brand_beamz',
    '{"id": "brand_beamz", "name": "BEAMZ", "status": "active", "description": "BeamZ Professional Lighting", "created_at": "2026-01-01T00:00:00Z", "updated_at": "2026-01-01T00:00:00Z"}',
    'brand_beamz'
) ON CONFLICT (doc_id) DO UPDATE SET body = EXCLUDED.body, updated_at = now();

-- DIGICO
INSERT INTO c_brands (doc_id, body, pub_id) VALUES
(
    'brand_digico',
    '{"id": "brand_digico", "name": "DIGICO", "status": "active", "description": "DiGiCo Digital Mixing Consoles", "created_at": "2026-01-01T00:00:00Z", "updated_at": "2026-01-01T00:00:00Z"}',
    'brand_digico'
) ON CONFLICT (doc_id) DO UPDATE SET body = EXCLUDED.body, updated_at = now();

-- DPA
INSERT INTO c_brands (doc_id, body, pub_id) VALUES
(
    'brand_dpa',
    '{"id": "brand_dpa", "name": "DPA", "status": "active", "description": "DPA Microphones", "created_at": "2026-01-01T00:00:00Z", "updated_at": "2026-01-01T00:00:00Z"}',
    'brand_dpa'
) ON CONFLICT (doc_id) DO UPDATE SET body = EXCLUDED.body, updated_at = now();

-- FOURIER AUDIO
INSERT INTO c_brands (doc_id, body, pub_id) VALUES
(
    'brand_fourier_audio',
    '{"id": "brand_fourier_audio", "name": "FOURIER AUDIO", "status": "active", "description": "Fourier Audio Spatial Processors", "created_at": "2026-01-01T00:00:00Z", "updated_at": "2026-01-01T00:00:00Z"}',
    'brand_fourier_audio'
) ON CONFLICT (doc_id) DO UPDATE SET body = EXCLUDED.body, updated_at = now();

-- JH Audio
INSERT INTO c_brands (doc_id, body, pub_id) VALUES
(
    'brand_jh_audio',
    '{"id": "brand_jh_audio", "name": "JH Audio", "status": "active", "description": "JH Audio In-Ear Monitors", "created_at": "2026-01-01T00:00:00Z", "updated_at": "2026-01-01T00:00:00Z"}',
    'brand_jh_audio'
) ON CONFLICT (doc_id) DO UPDATE SET body = EXCLUDED.body, updated_at = now();

-- KLANG
INSERT INTO c_brands (doc_id, body, pub_id) VALUES
(
    'brand_klang',
    '{"id": "brand_klang", "name": "KLANG", "status": "active", "description": "KLANG Immersive In-Ear Monitoring", "created_at": "2026-01-01T00:00:00Z", "updated_at": "2026-01-01T00:00:00Z"}',
    'brand_klang'
) ON CONFLICT (doc_id) DO UPDATE SET body = EXCLUDED.body, updated_at = now();

-- L-ACOUSTICS
INSERT INTO c_brands (doc_id, body, pub_id) VALUES
(
    'brand_l_acoustics',
    '{"id": "brand_l_acoustics", "name": "L-ACOUSTICS", "status": "active", "description": "L-Acoustics Professional Loudspeakers", "created_at": "2026-01-01T00:00:00Z", "updated_at": "2026-01-01T00:00:00Z"}',
    'brand_l_acoustics'
) ON CONFLICT (doc_id) DO UPDATE SET body = EXCLUDED.body, updated_at = now();

-- LUMINEX
INSERT INTO c_brands (doc_id, body, pub_id) VALUES
(
    'brand_luminex',
    '{"id": "brand_luminex", "name": "LUMINEX", "status": "active", "description": "Luminex Network Intelligence", "created_at": "2026-01-01T00:00:00Z", "updated_at": "2026-01-01T00:00:00Z"}',
    'brand_luminex'
) ON CONFLICT (doc_id) DO UPDATE SET body = EXCLUDED.body, updated_at = now();

-- MA LIGHTING
INSERT INTO c_brands (doc_id, body, pub_id) VALUES
(
    'brand_ma_lighting',
    '{"id": "brand_ma_lighting", "name": "MA LIGHTING", "status": "active", "description": "MA Lighting grandMA Consoles", "created_at": "2026-01-01T00:00:00Z", "updated_at": "2026-01-01T00:00:00Z"}',
    'brand_ma_lighting'
) ON CONFLICT (doc_id) DO UPDATE SET body = EXCLUDED.body, updated_at = now();

-- MADRIX
INSERT INTO c_brands (doc_id, body, pub_id) VALUES
(
    'brand_madrix',
    '{"id": "brand_madrix", "name": "MADRIX", "status": "active", "description": "MADRIX LED Lighting Control", "created_at": "2026-01-01T00:00:00Z", "updated_at": "2026-01-01T00:00:00Z"}',
    'brand_madrix'
) ON CONFLICT (doc_id) DO UPDATE SET body = EXCLUDED.body, updated_at = now();

-- RADIAL
INSERT INTO c_brands (doc_id, body, pub_id) VALUES
(
    'brand_radial',
    '{"id": "brand_radial", "name": "RADIAL", "status": "active", "description": "Radial Engineering Direct Boxes & Audio", "created_at": "2026-01-01T00:00:00Z", "updated_at": "2026-01-01T00:00:00Z"}',
    'brand_radial'
) ON CONFLICT (doc_id) DO UPDATE SET body = EXCLUDED.body, updated_at = now();

-- RCF
INSERT INTO c_brands (doc_id, body, pub_id) VALUES
(
    'brand_rcf',
    '{"id": "brand_rcf", "name": "RCF", "status": "active", "description": "RCF Professional Audio", "created_at": "2026-01-01T00:00:00Z", "updated_at": "2026-01-01T00:00:00Z"}',
    'brand_rcf'
) ON CONFLICT (doc_id) DO UPDATE SET body = EXCLUDED.body, updated_at = now();

-- SOUND DEVICES
INSERT INTO c_brands (doc_id, body, pub_id) VALUES
(
    'brand_sound_devices',
    '{"id": "brand_sound_devices", "name": "SOUND DEVICES", "status": "active", "description": "Sound Devices Audio Recorders & Mixers", "created_at": "2026-01-01T00:00:00Z", "updated_at": "2026-01-01T00:00:00Z"}',
    'brand_sound_devices'
) ON CONFLICT (doc_id) DO UPDATE SET body = EXCLUDED.body, updated_at = now();

-- TT+ Audio
INSERT INTO c_brands (doc_id, body, pub_id) VALUES
(
    'brand_tt_audio',
    '{"id": "brand_tt_audio", "name": "TT+ Audio", "status": "active", "description": "TT+ Audio Professional Speakers", "created_at": "2026-01-01T00:00:00Z", "updated_at": "2026-01-01T00:00:00Z"}',
    'brand_tt_audio'
) ON CONFLICT (doc_id) DO UPDATE SET body = EXCLUDED.body, updated_at = now();

-- Wisycom
INSERT INTO c_brands (doc_id, body, pub_id) VALUES
(
    'brand_wisycom',
    '{"id": "brand_wisycom", "name": "Wisycom", "status": "active", "description": "Wisycom Wireless Microphone Systems", "created_at": "2026-01-01T00:00:00Z", "updated_at": "2026-01-01T00:00:00Z"}',
    'brand_wisycom'
) ON CONFLICT (doc_id) DO UPDATE SET body = EXCLUDED.body, updated_at = now();

COMMIT;

-- Verify all 15 brands are now active
SELECT body->>'name' as brand_name, body->>'status' as status
FROM c_brands
WHERE body->>'name' IN ('BEAMZ', 'DIGICO', 'DPA', 'FOURIER AUDIO', 'JH Audio', 'KLANG', 'L-ACOUSTICS', 'LUMINEX', 'MA LIGHTING', 'MADRIX', 'RADIAL', 'RCF', 'SOUND DEVICES', 'TT+ Audio', 'Wisycom')
ORDER BY body->>'name';