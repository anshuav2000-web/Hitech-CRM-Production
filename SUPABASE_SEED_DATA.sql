-- ===========================================================================
-- Hi-Tech AVL CRM — Brand, Product & Package Seed Data
-- Run in Supabase SQL Editor AFTER applying SUPABASE_SCHEMA.sql
-- ===========================================================================

-- This script uses the document-store schema (jsonb body column)
-- Each table: c_brands, c_products, c_packages
-- Columns: doc_id (PK), body (jsonb), pub_id, updated_at

-- ===========================================================================
-- BRANDS
-- ===========================================================================

-- L-Acoustics
INSERT INTO c_brands (doc_id, body, pub_id) VALUES
(
    'brand_lacoustics',
    '{"id": "brand_lacoustics", "name": "L-Acoustics", "description": "French premium loudspeaker manufacturer. K2, KARA II, A-Series, X-Series, Syva. Amplified controllers LA12X, LA4X. Touring racks, rigging, cables, transport.", "is_active": true, "created_at": "2026-01-01T00:00:00Z", "updated_at": "2026-01-01T00:00:00Z"}',
    'brand_lacoustics'
) ON CONFLICT (doc_id) DO UPDATE SET body = EXCLUDED.body, updated_at = now();

-- RCF
INSERT INTO c_brands (doc_id, body, pub_id) VALUES
(
    'brand_rcf',
    '{"id": "brand_rcf", "name": "RCF", "description": "Italian professional audio. HDL line arrays, NX stage monitors, SUB subwoofers, TT coax monitors, KXM, CR control racks.", "is_active": true, "created_at": "2026-01-01T00:00:00Z", "updated_at": "2026-01-01T00:00:00Z"}',
    'brand_rcf'
) ON CONFLICT (doc_id) DO UPDATE SET body = EXCLUDED.body, updated_at = now();

-- DiGiCo
INSERT INTO c_brands (doc_id, body, pub_id) VALUES
(
    'brand_digico',
    '{"id": "brand_digico", "name": "DiGiCo", "description": "British digital mixing consoles. Quantum series (338, 225, 112), SD series (12, 10, 9), S-Series (21, 31). SD-Racks, MQ-Racks, D-Racks, Orange/Purple Box interface.", "is_active": true, "created_at": "2026-01-01T00:00:00Z", "updated_at": "2026-01-01T00:00:00Z"}',
    'brand_digico'
) ON CONFLICT (doc_id) DO UPDATE SET body = EXCLUDED.body, updated_at = now();

-- KLANG
INSERT INTO c_brands (doc_id, body, pub_id) VALUES
(
    'brand_klang',
    '{"id": "brand_klang", "name": "KLANG", "description": "Immersive in-ear monitoring. :konductor processors, :vokal, :dmi, :one/:one Pro, :kontroller, Immersive Personal Monitor System, :quelle headphone amps.", "is_active": true, "created_at": "2026-01-01T00:00:00Z", "updated_at": "2026-01-01T00:00:00Z"}',
    'brand_klang'
) ON CONFLICT (doc_id) DO UPDATE SET body = EXCLUDED.body, updated_at = now();

-- Fourier Audio
INSERT INTO c_brands (doc_id, body, pub_id) VALUES
(
    'brand_fourier',
    '{"id": "brand_fourier", "name": "Fourier Audio", "description": "Spatial audio processors. transform.engine (TE), transform.go (TG).", "is_active": true, "created_at": "2026-01-01T00:00:00Z", "updated_at": "2026-01-01T00:00:00Z"}',
    'brand_fourier'
) ON CONFLICT (doc_id) DO UPDATE SET body = EXCLUDED.body, updated_at = now();

-- ===========================================================================
-- PRODUCTS — L-ACOUSTICS
-- ===========================================================================

INSERT INTO c_products (doc_id, body, pub_id) VALUES
-- Enclosures
('prod_lac_k2',         '{"id":"prod_lac_k2","brand":"L-Acoustics","name":"K2 Line Array Element","model":"K2","category":"Loudspeakers","unit_price":185000,"description":"K2 Line Array Element — 3-way active line array element. 2x 12\" LF, 2x 6.5\" MF, 1x 3\" HF. 110° horizontal, 10° vertical. 139 dB SPL peak. Touring/install.","created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}',         'prod_lac_k2'),
('prod_lac_ks28',       '{"id":"prod_lac_ks28","brand":"L-Acoustics","name":"KS28 Subwoofer","model":"KS28","category":"Subwoofers","unit_price":245000,"description":"KS28 Subwoofer — 2x 18\" LF in bass-reflex. 143 dB SPL peak. Cardioid-capable. Companion to K2/KARA II.","created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}',       'prod_lac_ks28'),
('prod_lac_kara2',      '{"id":"prod_lac_kara2","brand":"L-Acoustics","name":"KARA II Downfill Enclosure","model":"KARA-II","category":"Loudspeakers","unit_price":98000,"description":"KARA II Downfill Enclosure — 2-way active. 2x 8\" LF, 1x 1.75\" HF. 110° x 10°. 136 dB SPL. Downfill/sidefill for K2.","created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}',      'prod_lac_kara2'),
('prod_lac_a15',        '{"id":"prod_lac_a15","brand":"L-Acoustics","name":"A15 Focus Line Array Element","model":"A15 Focus","category":"Loudspeakers","unit_price":145000,"description":"A15 Focus — 2-way active line array. 2x 10\" LF, 1x 1.75\" HF. 110° x 10°. 137 dB SPL. Theatre/install.","created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}',        'prod_lac_a15'),
('prod_lac_a10',        '{"id":"prod_lac_a10","brand":"L-Acoustics","name":"A10 Focus Line Array Element","model":"A10 Focus","category":"Loudspeakers","unit_price":115000,"description":"A10 Focus — 2-way active. 2x 8\" LF, 1x 1.75\" HF. 110° x 10°. 135 dB SPL. Compact install.","created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}',        'prod_lac_a10'),
('prod_lac_x4',         '{"id":"prod_lac_x4","brand":"L-Acoustics","name":"X4 Concert Enclosure","model":"X4","category":"Loudspeakers","unit_price":75000,"description":"X4 — 2-way passive coaxial. 1x 12\" LF + 1x 3\" HF. 90° x 50°. 133 dB SPL. Concert/foreground.","created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}',         'prod_lac_x4'),
('prod_lac_x8',         '{"id":"prod_lac_x8","brand":"L-Acoustics","name":"X8 Concert Enclosure","model":"X8","category":"Loudspeakers","unit_price":85000,"description":"X8 — 2-way passive coaxial. 1x 12\" LF + 1x 3\" HF. 90° x 50°. 135 dB SPL. Concert/foreground.","created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}',         'prod_lac_x8'),
('prod_lac_x12',        '{"id":"prod_lac_x12","brand":"L-Acoustics","name":"X12 Concert Enclosure","model":"X12","category":"Loudspeakers","unit_price":95000,"description":"X12 — 2-way passive coaxial. 1x 12\" LF + 1x 3\" HF. 90° x 50°. 137 dB SPL. Concert/foreground.","created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}',        'prod_lac_x12'),
('prod_lac_sb18',       '{"id":"prod_lac_sb18","brand":"L-Acoustics","name":"SB18 Subwoofer","model":"SB18","category":"Subwoofers","unit_price":195000,"description":"SB18 Subwoofer — 1x 18\" LF in bass-reflex. 138 dB SPL. Companion to A-Series/KARA II.","created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}',       'prod_lac_sb18'),
('prod_lac_ks21',       '{"id":"prod_lac_ks21","brand":"L-Acoustics","name":"KS21 Subwoofer","model":"KS21","category":"Subwoofers","unit_price":165000,"description":"KS21 Subwoofer — 1x 21\" LF in bass-reflex. 141 dB SPL. Companion to A-Series/K2.","created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}',       'prod_lac_ks21'),
('prod_lac_syva',       '{"id":"prod_lac_syva","brand":"L-Acoustics","name":"Syva Column System","model":"Syva","category":"Loudspeakers","unit_price":285000,"description":"Syva — All-in-one column system. 8x 3.5\" LF + 16x 1\" HF. 110° x 30°. 128 dB SPL. Install/clubhouse.","created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}',       'prod_lac_syva'),

-- Amplified Controllers
('prod_lac_la12x',      '{"id":"prod_lac_la12x","brand":"L-Acoustics","name":"LA12X Amplified Controller","model":"LA12X","category":"Amplified Controllers","unit_price":125000,"description":"LA12X — 4x 2600 W @ 4Ω. 12-ch DSP, Milan-AVB, AES67, Dante. 2U. Touring rack standard.","created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}',      'prod_lac_la12x'),
('prod_lac_la4x',       '{"id":"prod_lac_la4x","brand":"L-Acoustics","name":"LA4X Amplified Controller","model":"LA4X","category":"Amplified Controllers","unit_price":145000,"description":"LA4X — 4x 1000 W @ 8Ω. 4-ch DSP, Milan-AVB, AES67. 1U. Install/foreground.","created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}',       'prod_lac_la4x'),
('prod_lac_larak2',     '{"id":"prod_lac_larak2","brand":"L-Acoustics","name":"LA-RAK II AVB (3x LA12X touring rack)","model":"LA-RAK-II","category":"Racks","unit_price":265000,"description":"LA-RAK II — 3x LA12X pre-wired in 6U rack. Milan-AVB, redundant PSU, front-panel patch. Touring standard.","created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}',     'prod_lac_larak2'),

-- Rigging
('prod_lac_k2bump',     '{"id":"prod_lac_k2bump","brand":"L-Acoustics","name":"K2-BUMP Flying Frame","model":"K2-BUMP","category":"Rigging","unit_price":48000,"description":"K2-BUMP — Flying frame for K2/KARA II. 24 elements max. Integrated chain motor attachment.","created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}',     'prod_lac_k2bump'),
('prod_lac_k2bar',      '{"id":"prod_lac_k2bar","brand":"L-Acoustics","name":"K2-BAR Extension Bar","model":"K2-BAR","category":"Rigging","unit_price":16000,"description":"K2-BAR — Extension bar for K2-BUMP. Adds 2 elements per side.","created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}',      'prod_lac_k2bar'),
('prod_lac_k2rigbar',   '{"id":"prod_lac_k2rigbar","brand":"L-Acoustics","name":"K2-RIGBAR Rigging Bar + Pullback","model":"K2-RIGBAR","category":"Rigging","unit_price":28000,"description":"K2-RIGBAR — Rigging bar with pullback for K2/KARA II. Ground-stack or flown.","created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}',   'prod_lac_k2rigbar'),
('prod_lac_k2link',     '{"id":"prod_lac_k2link","brand":"L-Acoustics","name":"K2-LINK Rear Attachment","model":"K2-LINK","category":"Rigging","unit_price":12000,"description":"K2-LINK — Rear attachment for K2. Enables pullback/vertical splay.","created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}',     'prod_lac_k2link'),
('prod_lac_k2rakmount', '{"id":"prod_lac_k2rakmount","brand":"L-Acoustics","name":"K2-RAKMOUNT Cradle for LA-RAK","model":"K2-RAKMOUNT","category":"Rigging","unit_price":8500,"description":"K2-RAKMOUNT — Cradle for LA-RAK II in K2 hang. Secures rack to array.","created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}', 'prod_lac_k2rakmount'),
('prod_lac_sling2t',    '{"id":"prod_lac_sling2t","brand":"L-Acoustics","name":"LA-SLING2T 1m Chain Sling (2t)","model":"LA-SLING2T","category":"Rigging","unit_price":5500,"description":"LA-SLING2T — 1m chain sling, 2t WLL. For K2-BUMP motor attachment.","created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}',    'prod_lac_sling2t'),

-- Cables
('prod_lac_do7',        '{"id":"prod_lac_do7","brand":"L-Acoustics","name":"DO.7 Speaker Cable 8x4mm² CA-COM 0.7m","model":"DO.7","category":"Cables","unit_price":4000,"description":"DO.7 — 0.7m speaker cable, 8x4mm², CA-COM connectors. Inter-enclosure link.","created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}',        'prod_lac_do7'),
('prod_lac_do10',       '{"id":"prod_lac_do10","brand":"L-Acoustics","name":"DO10 Speaker Cable 8x4mm² CA-COM 10m","model":"DO10","category":"Cables","unit_price":9000,"description":"DO10 — 10m speaker cable, 8x4mm², CA-COM connectors. Amp to array.","created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}',       'prod_lac_do10'),
('prod_lac_do25',       '{"id":"prod_lac_do25","brand":"L-Acoustics","name":"DO25 Speaker Cable 8x4mm² CA-COM 25m","model":"DO25","category":"Cables","unit_price":17000,"description":"DO25 — 25m speaker cable, 8x4mm², CA-COM connectors. FOH to stage.","created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}',       'prod_lac_do25'),

-- Transport
('prod_lac_k2chariot',  '{"id":"prod_lac_k2chariot","brand":"L-Acoustics","name":"K2-CHARIOT (4x K2 transport)","model":"K2-CHARIOT","category":"Transport","unit_price":42000,"description":"K2-CHARIOT — Transport dolly for 4x K2. Stacked, covered, casters.","created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}',  'prod_lac_k2chariot'),
('prod_lac_kbumpflight','{"id":"prod_lac_kbumpflight","brand":"L-Acoustics","name":"K-BUMPFLIGHT (case for 2 K2-BUMP)","model":"K-BUMPFLIGHT","category":"Transport","unit_price":19500,"description":"K-BUMPFLIGHT — Flight case for 2x K2-BUMP frames. Padded, stackable.","created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}', 'prod_lac_kbumpflight'),

-- Protections
('prod_lac_ks28cov',    '{"id":"prod_lac_ks28cov","brand":"L-Acoustics","name":"KS28-COV Protective Cover","model":"KS28-COV","category":"Protections & Transportation","unit_price":5500,"description":"KS28-COV — Weather cover for KS28. Touring-grade fabric.","created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}',    'prod_lac_ks28cov'),
('prod_lac_ks28pla',    '{"id":"prod_lac_ks28pla","brand":"L-Acoustics","name":"KS28-PLA Removable Front Dolly","model":"KS28-PLA","category":"Protections & Transportation","unit_price":12000,"description":"KS28-PLA — Removable front dolly for KS28. Eases ground handling.","created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}', 'prod_lac_ks28pla')

ON CONFLICT (doc_id) DO UPDATE SET body = EXCLUDED.body, updated_at = now();

-- ===========================================================================
-- PRODUCTS — RCF
-- ===========================================================================

INSERT INTO c_products (doc_id, body, pub_id) VALUES
-- Line Arrays
('prod_rcf_hdl30a',     '{"id":"prod_rcf_hdl30a","brand":"RCF","name":"HDL 30-A Active Two-Way Line Array Module","model":"HDL 30-A","category":"Line Array","unit_price":175000,"description":"HDL 30-A — Active 2-way line array. 2x 10\" + 1x 4\" VC HF. 100° x 10°. 142 dB SPL. DSP, RDNet. Touring/install.","created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}',     'prod_rcf_hdl30a'),
('prod_rcf_hdl28a',     '{"id":"prod_rcf_hdl28a","brand":"RCF","name":"HDL 28-A Active Two-Way Line Array Module","model":"HDL 28-A","category":"Line Array","unit_price":145000,"description":"HDL 28-A — Active 2-way line array. 2x 8\" + 1x 3\" VC HF. 100° x 10°. 139 dB SPL. DSP, RDNet. Compact touring.","created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}',     'prod_rcf_hdl28a'),
('prod_rcf_hdl50a4k',   '{"id":"prod_rcf_hdl50a4k","brand":"RCF","name":"HDL 50-A 4K Active Three-Way Line Array Module","model":"HDL 50-A 4K","category":"Line Array","unit_price":340000,"description":"HDL 50-A 4K — Active 3-way line array. 2x 12\" + 4x 6.5\" + 2x 3\". 100° x 10°. 145 dB SPL. DSP, RDNet. Large format.","created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}',   'prod_rcf_hdl50a4k'),
('prod_rcf_hdl6a',      '{"id":"prod_rcf_hdl6a","brand":"RCF","name":"HDL 6-A Active Line Array Module","model":"HDL 6-A","category":"Line Array","unit_price":85000,"description":"HDL 6-A — Active 2-way line array. 2x 6\" + 1x 1.75\". 100° x 10°. 134 dB SPL. DSP, RDNet. Install/foreground.","created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}',      'prod_rcf_hdl6a'),

-- Subwoofers
('prod_rcf_hdl38as',    '{"id":"prod_rcf_hdl38as","brand":"RCF","name":"HDL 38-AS Active Flyable Subwoofer Module","model":"HDL 38-AS","category":"Subwoofers","unit_price":225000,"description":"HDL 38-AS — Active flyable subwoofer. 2x 15\". 141 dB SPL. Cardioid preset. Companion to HDL 30/28.","created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}',    'prod_rcf_hdl38as'),
('prod_rcf_sub9019as',  '{"id":"prod_rcf_sub9019as","brand":"RCF","name":"SUB 9019-AS High Power 19\" Active Subwoofer","model":"SUB 9019-AS","category":"Subwoofers","unit_price":125000,"description":"SUB 9019-AS — Active 19\" subwoofer. 1400 W. 136 dB SPL. Cardioid. For HDL 6-A / NX.","created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}',  'prod_rcf_sub9019as'),
('prod_rcf_sub9029as',  '{"id":"prod_rcf_sub9029as","brand":"RCF","name":"SUB 9029-AS High Power Dual 19\" Active Subwoofer","model":"SUB 9029-AS","category":"Subwoofers","unit_price":195000,"description":"SUB 9029-AS — Active dual 19\" subwoofer. 2800 W. 143 dB SPL. Cardioid. For HDL 30/50-A.","created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}',  'prod_rcf_sub9029as'),

-- Stage Monitors
('prod_rcf_nx915sma',   '{"id":"prod_rcf_nx915sma","brand":"RCF","name":"NX 915-SMA Professional Active Stage Monitor","model":"NX 915-SMA","category":"Stage Monitors","unit_price":65000,"description":"NX 915-SMA — Active coaxial monitor. 15\" + 1.4\". 90° x 60°. 132 dB SPL. FiRPHASE, RDNet.","created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}',   'prod_rcf_nx915sma'),
('prod_rcf_kxm25a',     '{"id":"prod_rcf_kxm25a","brand":"RCF","name":"KXM 25-A Active High Performance Coaxial Stage Monitor","model":"KXM 25-A","category":"Stage Monitors","unit_price":55000,"description":"KXM 25-A — Active coaxial. 12\" + 1.75\". 90° x 60°. 130 dB SPL. FiRPHASE.","created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}',     'prod_rcf_kxm25a'),
('prod_rcf_kxm20a',     '{"id":"prod_rcf_kxm20a","brand":"RCF","name":"KXM 20-A Active High Definition Stage Monitor","model":"KXM 20-A","category":"Stage Monitors","unit_price":42000,"description":"KXM 20-A — Active coaxial. 10\" + 1.4\". 90° x 60°. 128 dB SPL. FiRPHASE.","created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}',     'prod_rcf_kxm20a'),
('prod_rcf_tt25cxa',    '{"id":"prod_rcf_tt25cxa","brand":"RCF","name":"TT 25-CXA Active High Definition Coaxial Monitor","model":"TT 25-CXA","category":"Stage Monitors","unit_price":38000,"description":"TT 25-CXA — Active coaxial. 10\" + 1.4\". 90° x 60°. 127 dB SPL. Compact.","created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}',     'prod_rcf_tt25cxa'),

-- Control Racks
('prod_rcf_cr16nd',     '{"id":"prod_rcf_cr16nd","brand":"RCF","name":"CR 16-ND Control Rack","model":"CR 16-ND","category":"Control Racks","unit_price":95000,"description":"CR 16-ND — 16-ch DSP rack. 16 in / 16 out. Dante, AES67, RDNet. 2U. System processing.","created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}',     'prod_rcf_cr16nd')

ON CONFLICT (doc_id) DO UPDATE SET body = EXCLUDED.body, updated_at = now();

-- ===========================================================================
-- PRODUCTS — DIGICO
-- ===========================================================================

INSERT INTO c_products (doc_id, body, pub_id) VALUES
-- Consoles
('prod_digico_q338',    '{"id":"prod_digico_q338","brand":"DiGiCo","name":"Quantum 338 Digital Mixing Console","model":"Quantum 338","category":"Consoles","unit_price":4800000,"description":"Quantum 338 — Flagship 338-ch digital console. Nodal processing, Mustard EQ, Spice Rack, dual engine. 24 x MADI, Optocore, Dante. Touring/broadcast.","created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}',    'prod_digico_q338'),
('prod_digico_q225',    '{"id":"prod_digico_q225","brand":"DiGiCo","name":"Quantum 225 Digital Mixing Console","model":"Quantum 225","category":"Consoles","unit_price":1950000,"description":"Quantum 225 — 225-ch digital console. Single/dual screen. Nodal, Mustard, Spice. 12 x MADI, Optocore, Dante. Theatre/touring.","created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}',    'prod_digico_q225'),
('prod_digico_q112',    '{"id":"prod_digico_q112","brand":"DiGiCo","name":"Quantum 112 Digital Mixing Console","model":"Quantum 112","category":"Consoles","unit_price":950000,"description":"Quantum 112 — 112-ch digital console. Nodal, Mustard, Spice. 12 x MADI, Optocore. Corporate/theatre/install.","created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}',    'prod_digico_q112'),
('prod_digico_sd12',    '{"id":"prod_digico_sd12","brand":"DiGiCo","name":"SD12 Digital Mixing Console","model":"SD12","category":"Consoles","unit_price":780000,"description":"SD12 — 96-ch digital console. Dynamic EQ, multiband comp. 8 x MADI, Optocore. Live/broadcast/corporate.","created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}',    'prod_digico_sd12'),
('prod_digico_sd10',    '{"id":"prod_digico_sd10","brand":"DiGiCo","name":"SD10 Digital Mixing Console","model":"SD10","category":"Consoles","unit_price":720000,"description":"SD10 — 72-ch digital console. Dynamic EQ. 8 x MADI, Optocore. Live/theatre/broadcast.","created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}',    'prod_digico_sd10'),
('prod_digico_sd9',     '{"id":"prod_digico_sd9","brand":"DiGiCo","name":"SD9 Digital Mixing Console","model":"SD9","category":"Consoles","unit_price":620000,"description":"SD9 — 64-ch digital console. Dynamic EQ. 8 x MADI, Optocore. Live/broadcast/IEM.","created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}',     'prod_digico_sd9'),

-- S-Series
('prod_digico_s21',     '{"id":"prod_digico_s21","brand":"DiGiCo","name":"S21 Console with A168 Stage Rack","model":"S21","category":"S-Series","unit_price":420000,"description":"S21 — 24-ch digital console + A168 (16x8). Compact install/HoW. 2x MADI.","created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}',     'prod_digico_s21'),
('prod_digico_s31',     '{"id":"prod_digico_s31","brand":"DiGiCo","name":"S31 Console with A168 Stage Rack","model":"S31","category":"S-Series","unit_price":580000,"description":"S31 — 32-ch digital console + A168 (16x8). Install/HoW. 2x MADI, Optocore.","created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}',     'prod_digico_s31'),

-- Racks
('prod_digico_sdrack',    '{"id":"prod_digico_sdrack","brand":"DiGiCo","name":"SD-Rack 192kHz (unloaded)","model":"SD-Rack","category":"Racks","unit_price":380000,"description":"SD-Rack — 192kHz I/O rack, 8 slots. MADI/Optocore. Unloaded (add cards). Touring/install.","created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}',    'prod_digico_sdrack'),
('prod_digico_sdrack_o',  '{"id":"prod_digico_sdrack_o","brand":"DiGiCo","name":"SD-Rack 192kHz with HMA Optics","model":"SD-Rack-O","category":"Racks","unit_price":465000,"description":"SD-Rack with HMA (Hybrid MADI/AVB) Optocore. 192kHz, redundant.","created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}', 'prod_digico_sdrack_o'),
('prod_digico_sdrack_nc', '{"id":"prod_digico_sdrack_nc","brand":"DiGiCo","name":"SD-Rack 192kHz with OpticalCON","model":"SD-Rack-NC","category":"Racks","unit_price":395000,"description":"SD-Rack with OpticalCON (SM/MM). 192kHz. Long-haul fiber.","created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}', 'prod_digico_sdrack_nc'),
('prod_digico_sdrack_st', '{"id":"prod_digico_sdrack_st","brand":"DiGiCo","name":"SD-Rack 192kHz with ST Optics","model":"SD-Rack-ST","category":"Racks","unit_price":380000,"description":"SD-Rack with ST connectors. 192kHz. Standard fiber.","created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}', 'prod_digico_sdrack_st'),
('prod_digico_sdmini',    '{"id":"prod_digico_sdmini","brand":"DiGiCo","name":"SD-MINI Rack 192kHz (unloaded)","model":"SD-MINI Rack","category":"Racks","unit_price":240000,"description":"SD-MINI — Compact 192kHz I/O, 4 slots. MADI/Optocore. Install/broadcast.","created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}',    'prod_digico_sdmini'),
('prod_digico_sdmini_o',  '{"id":"prod_digico_sdmini_o","brand":"DiGiCo","name":"SD-MINI Rack 192kHz with HMA Optics","model":"SD-MINI Rack-O","category":"Racks","unit_price":315000,"description":"SD-MINI with HMA Optocore. 4 slots, redundant.","created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}', 'prod_digico_sdmini_o'),
('prod_digico_sdnano_o',  '{"id":"prod_digico_sdnano_o","brand":"DiGiCo","name":"SD-NANO Rack with HMA Optics","model":"SD-NANO Rack-O","category":"Racks","unit_price":165000,"description":"SD-NANO — Ultra-compact 192kHz, 2 slots. HMA Optocore. Portable.","created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}', 'prod_digico_sdnano_o'),
('prod_digico_mqrack',    '{"id":"prod_digico_mqrack","brand":"DiGiCo","name":"MQ-Rack (with Q225 set, 15% disc)","model":"MQ-Rack","category":"Racks","unit_price":95000,"description":"MQ-Rack — MADI-only I/O, 8 slots. Paired with Quantum 225.","created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}',    'prod_digico_mqrack'),
('prod_digico_dqrack',    '{"id":"prod_digico_dqrack","brand":"DiGiCo","name":"DQ-Rack","model":"DQ-Rack","category":"Racks","unit_price":115000,"description":"DQ-Rack — Dante + MADI I/O, 8 slots. Quantum series companion.","created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}',    'prod_digico_dqrack'),
('prod_digico_drack1',    '{"id":"prod_digico_drack1","brand":"DiGiCo","name":"D-Rack - Single PSU","model":"D-Rack-1","category":"Racks","unit_price":118000,"description":"D-Rack — Dante I/O, 8 slots. Single PSU. Quantum companion.","created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}',    'prod_digico_drack1'),
('prod_digico_drack2',    '{"id":"prod_digico_drack2","brand":"DiGiCo","name":"D-Rack - Dual PSU","model":"D-Rack-2","category":"Racks","unit_price":96000,"description":"D-Rack — Dante I/O, 8 slots. Dual redundant PSU.","created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}',    'prod_digico_drack2'),

-- Interface Boxes
('prod_digico_orange',    '{"id":"prod_digico_orange","brand":"DiGiCo","name":"Orange Box (Format Converter)","model":"Orange Box","category":"Interface Boxes","unit_price":14500,"description":"Orange Box — MADI/Dante/AES format converter. 64-ch @ 96kHz. Portable.","created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}',    'prod_digico_orange'),
('prod_digico_purple_hma','{"id":"prod_digico_purple_hma","brand":"DiGiCo","name":"Purple Box - Multimode HMA","model":"Purple Box-HMA","category":"Interface Boxes","unit_price":465000,"description":"Purple Box — HMA (MADI/AVB) multimode fiber. 64-ch. Rackmount.","created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}', 'prod_digico_purple_hma'),

-- Fourier Audio
('prod_digico_fourier_te','{"id":"prod_digico_fourier_te","brand":"DiGiCo","name":"Fourier Audio transform.engine","model":"Fourier TE","category":"Fourier Engine","unit_price":550000,"description":"transform.engine — Spatial audio processor. 64-ch I/O. Object-based mixing. Dante/AVB.","created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}', 'prod_digico_fourier_te'),
('prod_digico_fourier_tg','{"id":"prod_digico_fourier_tg","brand":"DiGiCo","name":"Fourier Audio transform.go","model":"Fourier TG","category":"Fourier Engine","unit_price":210000,"description":"transform.go — Compact spatial processor. 32-ch I/O. Object-based. Dante.","created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}', 'prod_digico_fourier_tg')

ON CONFLICT (doc_id) DO UPDATE SET body = EXCLUDED.body, updated_at = now();

-- ===========================================================================
-- PRODUCTS — KLANG
-- ===========================================================================

INSERT INTO c_products (doc_id, body, pub_id) VALUES
('prod_klang_kond',      '{"id":"prod_klang_kond","brand":"KLANG","name":"KLANG:konductor 128 Input Processor","model":"KLANG:konductor","category":"IEM Processors","unit_price":570009,"description":"konductor — 128-ch immersive IEM processor. Object-based, binaural, ambisonics. Optocore/Dante/MADI.","created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}',      'prod_klang_kond'),
('prod_klang_vokal',     '{"id":"prod_klang_vokal","brand":"KLANG","name":"KLANG:vokal Personal Mixer","model":"KLANG:vokal","category":"IEM Processors","unit_price":84352,"description":"vokal — Personal mixer for konductor. 16-ch, color touchscreen, headphone amp. PoE.","created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}',     'prod_klang_vokal'),
('prod_klang_dmi',       '{"id":"prod_klang_dmi","brand":"KLANG","name":"KLANG:dmi Dante/MADI Interface","model":"KLANG:dmi","category":"IEM Processors","unit_price":59403,"description":"dmi — Dante/MADI interface for konductor. 64-ch I/O. Redundant.","created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}',       'prod_klang_dmi'),
('prod_klang_one_pro',   '{"id":"prod_klang_one_pro","brand":"KLANG","name":"KLANG:one Pro In-Ear Monitor","model":"KLANG:one Pro","category":"IEM Processors","unit_price":9158,"description":"one Pro — Universal-fit IEM. 3-way, custom drivers. Professional.","created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}',   'prod_klang_one_pro'),
('prod_klang_one',       '{"id":"prod_klang_one","brand":"KLANG","name":"KLANG:one In-Ear Monitor","model":"KLANG:one","category":"IEM Processors","unit_price":9158,"description":"one — Universal-fit IEM. 3-way. Professional monitoring.","created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}',       'prod_klang_one'),
('prod_klang_kontrol',   '{"id":"prod_klang_kontrol","brand":"KLANG","name":"KLANG:kontroller Hardware Controller","model":"KLANG:kontroller","category":"Controllers","unit_price":14553,"description":"kontroller — Hardware controller for konductor/vokal. Touchscreen, encoders.","created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}',   'prod_klang_kontrol'),
('prod_klang_kontrol6',  '{"id":"prod_klang_kontrol6","brand":"KLANG","name":"KLANG:kontroller Bundle (6x)","model":"KLANG:kontroller6","category":"Controllers","unit_price":20665,"description":"kontroller 6-pack — Bundle for monitor engineers.","created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}',  'prod_klang_kontrol6'),
('prod_klang_ipms',      '{"id":"prod_klang_ipms","brand":"KLANG","name":"KLANG Immersive Personal Monitor System (pkg)","model":"KLANG IPMS","category":"Packages","unit_price":16532,"description":"IPMS — Complete personal monitor system package.","created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}',      'prod_klang_ipms'),
('prod_klang_quelle',    '{"id":"prod_klang_quelle","brand":"KLANG","name":"KLANG:quelle Compact Headphone Amp","model":"KLANG:quelle","category":"Breakout","unit_price":11642,"description":"quelle — Compact headphone amplifier. 4-ch, low noise. Portable.","created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}',    'prod_klang_quelle'),
('prod_klang_quelle_xdm','{"id":"prod_klang_quelle_xdm","brand":"KLANG","name":"KLANG:quelle XDM Breakout Box - Dante & MADI","model":"KLANG:quelle XDM","category":"Breakout","unit_price":141734,"description":"quelle XDM — Dante/MADI breakout. 16-ch I/O. Headphone amp.","created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}', 'prod_klang_quelle_xdm')

ON CONFLICT (doc_id) DO UPDATE SET body = EXCLUDED.body, updated_at = now();

-- ===========================================================================
-- PRODUCTS — FOURIER AUDIO
-- ===========================================================================

INSERT INTO c_products (doc_id, body, pub_id) VALUES
('prod_fourier_te',      '{"id":"prod_fourier_te","brand":"Fourier Audio","name":"Fourier Audio transform.engine","model":"transform.engine","category":"Spatial Processors","unit_price":550000,"description":"transform.engine — 64-ch spatial audio processor. Object-based mixing, binaural rendering, ambisonics. Dante, AVB, AES67. 2U rack.","created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}',      'prod_fourier_te'),
('prod_fourier_tg',      '{"id":"prod_fourier_tg","brand":"Fourier Audio","name":"Fourier Audio transform.go","model":"transform.go","category":"Spatial Processors","unit_price":210000,"description":"transform.go — 32-ch compact spatial processor. Object-based, binaural. Dante, USB. Desktop/1U.","created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}',      'prod_fourier_tg')

ON CONFLICT (doc_id) DO UPDATE SET body = EXCLUDED.body, updated_at = now();

-- ===========================================================================
-- PACKAGES — L-ACOUSTICS
-- ===========================================================================

INSERT INTO c_packages (doc_id, body, pub_id) VALUES
(
    'pkg_lac_k2_small',
    '{"id":"pkg_lac_k2_small","brand":"L-Acoustics","name":"K2 PA · Small (≤1500 pax)","description":"Single-side hang of 8x K2 + 4x KS28 + 2x LA12X + full rigging + cabling. For mid-size halls, banquets, corporate events.","items":[{"product_id":"prod_lac_k2","qty":8},{"product_id":"prod_lac_ks28","qty":4},{"product_id":"prod_lac_la12x","qty":2},{"product_id":"prod_lac_larak2","qty":1},{"product_id":"prod_lac_k2bump","qty":1},{"product_id":"prod_lac_k2rigbar","qty":1},{"product_id":"prod_lac_do25","qty":2},{"product_id":"prod_lac_do7","qty":4},{"product_id":"prod_lac_k2chariot","qty":2}],"fixed_price_inr":2850000,"created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}',
    'pkg_lac_k2_small'
) ON CONFLICT (doc_id) DO UPDATE SET body = EXCLUDED.body, updated_at = now();

INSERT INTO c_packages (doc_id, body, pub_id) VALUES
(
    'pkg_lac_k2_medium',
    '{"id":"pkg_lac_k2_medium","brand":"L-Acoustics","name":"K2 PA · Medium (≤5000 pax)","description":"Stereo hang: 16x K2 + 8x KS28 + 4x LA12X + full rigging + cabling. Auditoriums, concerts, festivals.","items":[{"product_id":"prod_lac_k2","qty":16},{"product_id":"prod_lac_ks28","qty":8},{"product_id":"prod_lac_la12x","qty":4},{"product_id":"prod_lac_larak2","qty":2},{"product_id":"prod_lac_k2bump","qty":2},{"product_id":"prod_lac_k2bar","qty":2},{"product_id":"prod_lac_k2rigbar","qty":2},{"product_id":"prod_lac_do25","qty":4},{"product_id":"prod_lac_do10","qty":2},{"product_id":"prod_lac_do7","qty":8},{"product_id":"prod_lac_k2chariot","qty":4},{"product_id":"prod_lac_kbumpflight","qty":1}],"fixed_price_inr":5200000,"created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}',
    'pkg_lac_k2_medium'
) ON CONFLICT (doc_id) DO UPDATE SET body = EXCLUDED.body, updated_at = now();

INSERT INTO c_packages (doc_id, body, pub_id) VALUES
(
    'pkg_lac_k2_large',
    '{"id":"pkg_lac_k2_large","brand":"L-Acoustics","name":"K2 PA · Large touring (10000+ pax)","description":"Stadium / large touring: 24x K2 + 16x KS28 + 8x LA12X (3 racks) + redundant rigging + transport.","items":[{"product_id":"prod_lac_k2","qty":24},{"product_id":"prod_lac_ks28","qty":16},{"product_id":"prod_lac_la12x","qty":8},{"product_id":"prod_lac_larak2","qty":3},{"product_id":"prod_lac_k2bump","qty":2},{"product_id":"prod_lac_k2bar","qty":4},{"product_id":"prod_lac_k2rigbar","qty":2},{"product_id":"prod_lac_k2link","qty":4},{"product_id":"prod_lac_sling2t","qty":4},{"product_id":"prod_lac_do25","qty":8},{"product_id":"prod_lac_do10","qty":4},{"product_id":"prod_lac_do7","qty":12},{"product_id":"prod_lac_k2chariot","qty":6},{"product_id":"prod_lac_kbumpflight","qty":2}],"fixed_price_inr":8500000,"created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}',
    'pkg_lac_k2_large'
) ON CONFLICT (doc_id) DO UPDATE SET body = EXCLUDED.body, updated_at = now();

INSERT INTO c_packages (doc_id, body, pub_id) VALUES
(
    'pkg_lac_kara2_club',
    '{"id":"pkg_lac_kara2_club","brand":"L-Acoustics","name":"KARA II Club System","description":"12x KARA II + 4x SB18 + 2x LA4X + cabling. For mid-size venues, clubs, theatres.","items":[{"product_id":"prod_lac_kara2","qty":12},{"product_id":"prod_lac_sb18","qty":4},{"product_id":"prod_lac_la4x","qty":2},{"product_id":"prod_lac_do25","qty":2},{"product_id":"prod_lac_do10","qty":2},{"product_id":"prod_lac_do7","qty":6}],"fixed_price_inr":2100000,"created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}',
    'pkg_lac_kara2_club'
) ON CONFLICT (doc_id) DO UPDATE SET body = EXCLUDED.body, updated_at = now();

INSERT INTO c_packages (doc_id, body, pub_id) VALUES
(
    'pkg_lac_a15_theatre',
    '{"id":"pkg_lac_a15_theatre","brand":"L-Acoustics","name":"A15 Theatre Package","description":"8x A15 Focus + 4x KS21 + 2x LA12X. Theatrical / performing arts installations.","items":[{"product_id":"prod_lac_a15","qty":8},{"product_id":"prod_lac_ks21","qty":4},{"product_id":"prod_lac_la12x","qty":2},{"product_id":"prod_lac_do25","qty":2},{"product_id":"prod_lac_do7","qty":8}],"fixed_price_inr":3200000,"created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}',
    'pkg_lac_a15_theatre'
) ON CONFLICT (doc_id) DO UPDATE SET body = EXCLUDED.body, updated_at = now();

-- ===========================================================================
-- PACKAGES — RCF
-- ===========================================================================

INSERT INTO c_packages (doc_id, body, pub_id) VALUES
(
    'pkg_rcf_hdl30_small',
    '{"id":"pkg_rcf_hdl30_small","brand":"RCF","name":"HDL 30-A Line Array · Small","description":"8x HDL 30-A + 4x HDL 38-AS + cabling. Medium halls / banquets.","items":[{"product_id":"prod_rcf_hdl30a","qty":8},{"product_id":"prod_rcf_hdl38as","qty":4}],"fixed_price_inr":2300000,"created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}',
    'pkg_rcf_hdl30_small'
) ON CONFLICT (doc_id) DO UPDATE SET body = EXCLUDED.body, updated_at = now();

INSERT INTO c_packages (doc_id, body, pub_id) VALUES
(
    'pkg_rcf_hdl30_medium',
    '{"id":"pkg_rcf_hdl30_medium","brand":"RCF","name":"HDL 30-A Line Array · Medium","description":"16x HDL 30-A + 8x HDL 38-AS + cabling. Auditoriums / concerts.","items":[{"product_id":"prod_rcf_hdl30a","qty":16},{"product_id":"prod_rcf_hdl38as","qty":8}],"fixed_price_inr":4400000,"created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}',
    'pkg_rcf_hdl30_medium'
) ON CONFLICT (doc_id) DO UPDATE SET body = EXCLUDED.body, updated_at = now();

INSERT INTO c_packages (doc_id, body, pub_id) VALUES
(
    'pkg_rcf_hdl28_compact',
    '{"id":"pkg_rcf_hdl28_compact","brand":"RCF","name":"HDL 28-A Compact System","description":"8x HDL 28-A + 4x SUB 9019-AS. Compact touring / corporate events.","items":[{"product_id":"prod_rcf_hdl28a","qty":8},{"product_id":"prod_rcf_sub9019as","qty":4}],"fixed_price_inr":1800000,"created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}',
    'pkg_rcf_hdl28_compact'
) ON CONFLICT (doc_id) DO UPDATE SET body = EXCLUDED.body, updated_at = now();

INSERT INTO c_packages (doc_id, body, pub_id) VALUES
(
    'pkg_rcf_hdl50_large',
    '{"id":"pkg_rcf_hdl50_large","brand":"RCF","name":"HDL 50-A 4K Large Format","description":"12x HDL 50-A 4K + 8x SUB 9029-AS. Stadium / large festivals.","items":[{"product_id":"prod_rcf_hdl50a4k","qty":12},{"product_id":"prod_rcf_sub9029as","qty":8}],"fixed_price_inr":7800000,"created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}',
    'pkg_rcf_hdl50_large'
) ON CONFLICT (doc_id) DO UPDATE SET body = EXCLUDED.body, updated_at = now();

-- ===========================================================================
-- PACKAGES — DIGICO
-- ===========================================================================

INSERT INTO c_packages (doc_id, body, pub_id) VALUES
(
    'pkg_digico_q338_touring',
    '{"id":"pkg_digico_q338_touring","brand":"DiGiCo","name":"Quantum 338 Touring Package","description":"Quantum 338 + SD-Rack + D-Rack-2 + HMA Optics. Full touring I/O.","items":[{"product_id":"prod_digico_q338","qty":1},{"product_id":"prod_digico_sdrack","qty":1},{"product_id":"prod_digico_drack2","qty":1},{"product_id":"prod_digico_sdrack_o","qty":1}],"fixed_price_inr":6800000,"created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}',
    'pkg_digico_q338_touring'
) ON CONFLICT (doc_id) DO UPDATE SET body = EXCLUDED.body, updated_at = now();

INSERT INTO c_packages (doc_id, body, pub_id) VALUES
(
    'pkg_digico_q225_single',
    '{"id":"pkg_digico_q225_single","brand":"DiGiCo","name":"Quantum 225 Single Screen","description":"Quantum 225 + SD-Rack + MADI. Medium shows / theatre / corporate.","items":[{"product_id":"prod_digico_q225","qty":1},{"product_id":"prod_digico_sdrack","qty":1},{"product_id":"prod_digico_drack1","qty":1}],"fixed_price_inr":3200000,"created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}',
    'pkg_digico_q225_single'
) ON CONFLICT (doc_id) DO UPDATE SET body = EXCLUDED.body, updated_at = now();

INSERT INTO c_packages (doc_id, body, pub_id) VALUES
(
    'pkg_digico_sd12_live',
    '{"id":"pkg_digico_sd12_live","brand":"DiGiCo","name":"SD12 Live Package","description":"SD12 + 2x MQ-Rack + cabling. Live / broadcast / corporate.","items":[{"product_id":"prod_digico_sd12","qty":1},{"product_id":"prod_digico_mqrack","qty":2}],"fixed_price_inr":2400000,"created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}',
    'pkg_digico_sd12_live'
) ON CONFLICT (doc_id) DO UPDATE SET body = EXCLUDED.body, updated_at = now();

INSERT INTO c_packages (doc_id, body, pub_id) VALUES
(
    'pkg_digico_sd9_broadcast',
    '{"id":"pkg_digico_sd9_broadcast","brand":"DiGiCo","name":"SD9 Broadcast Package","description":"SD9 Dual PSU + SD-Rack + MADI. Broadcast / IEM monitoring.","items":[{"product_id":"prod_digico_sd9","qty":1},{"product_id":"prod_digico_sdrack","qty":1},{"product_id":"prod_digico_drack1","qty":1}],"fixed_price_inr":1800000,"created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}',
    'pkg_digico_sd9_broadcast'
) ON CONFLICT (doc_id) DO UPDATE SET body = EXCLUDED.body, updated_at = now();

INSERT INTO c_packages (doc_id, body, pub_id) VALUES
(
    'pkg_digico_s21_house_worship',
    '{"id":"pkg_digico_s21_house_worship","brand":"DiGiCo","name":"S21 House of Worship","description":"S21 + A168 Stage Rack + cabling. HoW / install.","items":[{"product_id":"prod_digico_s21","qty":1}],"fixed_price_inr":1200000,"created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}',
    'pkg_digico_s21_house_worship'
) ON CONFLICT (doc_id) DO UPDATE SET body = EXCLUDED.body, updated_at = now();

-- ===========================================================================
-- VERIFICATION QUERIES
-- ===========================================================================

-- Check brands
-- SELECT body->>'name' as brand, count(*) FROM c_brands GROUP BY body->>'name';

-- Check products by brand
-- SELECT body->>'brand' as brand, body->>'category' as category, count(*) as count
-- FROM c_products GROUP BY body->>'brand', body->>'category' ORDER BY brand, category;

-- Check packages by brand
-- SELECT body->>'brand' as brand, count(*) as packages
-- FROM c_packages GROUP BY body->>'brand';

-- Check total products
-- SELECT count(*) FROM c_products;

-- ===========================================================================
-- END OF SEED DATA
-- ===========================================================================