# QUOTATION API AUDIT REPORT

**Project:** Hi-Tech AVL CRM — Enterprise Quotation Builder  
**Date:** 2026-12-08  
**Scope:** Complete audit of all quotation-related API endpoints, request/response shapes, authentication, and data flow

---

## EXECUTIVE SUMMARY

The backend has **14 quotation-related endpoints** but is **missing 3 critical endpoints** (list, get-by-id, PDF). The existing endpoints work for the happy path but have **field mapping mismatches** with the frontend, **incomplete validation**, and **hardcoded business logic** that should be configurable.

---

## 1. QUOTATION ENDPOINTS INVENTORY

### Existing Endpoints (server.py)

| # | Endpoint | Method | Line | Status | Auth | Purpose |
|---|----------|--------|------|--------|------|---------|
| 1 | `/quotations` | POST | 2371 | ✅ WORKS | JWT | Create quotation from lead |
| 2 | `/quotations/{id}/duplicate` | POST | 2456 | ✅ WORKS | JWT | Duplicate quotation |
| 3 | `/quotations/{id}/share` | POST | 2491 | ✅ WORKS | JWT | Share via email/WhatsApp/link/print |
| 4 | `/quotations/{id}/approval` | POST | 2551 | ✅ WORKS | JWT | Approve/reject/submit/reopen |
| 5 | `/public/quotation/{token}` | GET | 2638 | ✅ WORKS | NONE | Public unauthenticated view |
| 6 | `/quotations/ai-recommend` | POST | 2686 | ⚠️ MOCK | JWT | AI accessory recommendations |
| 7 | `/quotations/{id}/convert-to-sales-order` | POST | 2722 | ✅ WORKS | JWT | Convert to sales order |
| 8 | `/quotations/{id}/convert-to-po` | POST | 2745 | ✅ WORKS | JWT | Convert to customer PO |
| 9 | `/quotations/{id}/convert-to-project` | POST | 2881 | ✅ WORKS | JWT | Convert to project |
| 10 | `/quotations/{id}/convert-to-invoice` | POST | 2905 | ✅ WORKS | JWT | Convert to invoice |

### MISSING Critical Endpoints

| # | Endpoint | Method | Required For | Priority |
|---|----------|--------|--------------|----------|
| 11 | `/quotations` | GET | Quotations dashboard, list view | 🔴 CRITICAL |
| 12 | `/quotations/{id}` | GET | Edit quotation, preload data | 🔴 CRITICAL |
| 13 | `/quotations/{id}/pdf` | GET | PDF generation, print | 🔴 CRITICAL |
| 14 | `/quotations/{id}` | PATCH | Update quotation (partial) | 🟡 HIGH |
| 15 | `/quotations/{id}` | DELETE | Delete quotation | 🟡 HIGH |

---

## 2. ENDPOINT DETAILED ANALYSIS

### 2.1 POST /quotations (Create)

**Request Model:** `QuotationCreate`
```python
class QuotationCreate(BaseModel):
    lead_id: str
    items: List[QuotationLine]
    template_type: Optional[str] = "Corporate"
    shipping_charges: float = 0.0
    installation_charges: float = 0.0
    amc_charges: float = 0.0
    valid_until: Optional[datetime] = None
    terms: Optional[str] = None
    executive_summary: Optional[str] = None

class QuotationLine(BaseModel):
    product: str
    brand: Optional[str] = None
    qty: int = 1
    unit_price: float
    pricing_tier: Optional[str] = "MSRP"
    discount_pct: float = 0.0
    fixed_discount: float = 0.0
    tax_pct: float = 18.0
    components: Optional[str] = None
    product_id: Optional[str] = None
    accessories: List[str] = []
```

**Response:** Full quotation document with `quote_no`, computed totals, `status: "draft"`

**Issues:**
- ❌ No validation that `lead_id` exists and is accessible
- ❌ No validation that `product_id` references valid products
- ❌ No validation that `pricing_tier` is valid
- ❌ `tax_pct` accepted from client - should come from GST config
- ❌ No `customer_id` or `project_id` in create payload (frontend needs this)

**Frontend Payload Mismatch:**
```javascript
// Frontend sends (QuotationBuilder.js line 305-325):
{
  lead_id: "lead-uuid",
  template_type: "Corporate",
  items: [{
    product: "K2 Line Array (K2)",
    brand: "L-Acoustics",
    qty: 8,
    unit_price: 185000,
    pricing_tier: "MSRP",
    discount_pct: 0,
    fixed_discount: 0,
    tax_pct: 18,
    components: null,
    product_id: "prod_lac_k2"
  }],
  shipping_charges: 50000,
  installation_charges: 100000,
  amc_charges: 0,
  terms: "Payment: 50% advance...",
  executive_summary: "Project summary"
}

// Backend expects: SAME - but ignores customer_id, project_id
```

**Fix Required:** Add `customer_id` and `project_id` to `QuotationCreate` model.

---

### 2.2 GET /quotations (List) - MISSING

**Required For:** Quotations.js dashboard page

**Proposed Implementation:**
```python
@api.get("/quotations")
async def list_quotations(
    user: dict = Depends(get_current_user),
    status: Optional[str] = None,
    lead_id: Optional[str] = None,
    customer_id: Optional[str] = None,
    project_id: Optional[str] = None,
    limit: int = 50,
    offset: int = 0
):
    q = {}
    if status:
        q["status"] = status
    if lead_id:
        q["lead_id"] = lead_id
    if customer_id:
        q["customer_id"] = customer_id
    if project_id:
        q["project_id"] = project_id
    
    # Permission filtering
    allowed = _allowed_brands(user)  # Not applicable for quotations
    # Instead filter by assigned leads
    if not is_admin_role(user):
        # Get lead IDs assigned to user
        lead_ids = await db.leads.find({"assigned_to": user["id"]}, {"_id": 0, "id": 1}).to_list(1000)
        lead_ids = [l["id"] for l in lead_ids]
        q["lead_id"] = {"$in": lead_ids}
    
    rows = await db.quotations.find(q, {"_id": 0}).sort("created_at", -1).skip(offset).limit(limit).to_list(limit)
    return rows
```

---

### 2.3 GET /quotations/{id} (Get Single) - MISSING

**Required For:** QuotationBuilder.js edit mode (`?edit=quote_id`)

**Proposed Implementation:**
```python
@api.get("/quotations/{quote_id}")
async def get_quotation(quote_id: str, user: dict = Depends(get_current_user)):
    q = await db.quotations.find_one({"id": quote_id}, {"_id": 0})
    if not q:
        raise HTTPException(status_code=404, detail="Quotation not found")
    
    # Permission check
    lead = await db.leads.find_one({"id": q["lead_id"]}, {"_id": 0, "assigned_to": 1})
    if not is_admin_role(user) and lead and lead.get("assigned_to") != user["id"]:
        raise HTTPException(status_code=403, detail="Not assigned to you")
    
    # Enrich with lead/client/project details
    if q.get("lead_id"):
        q["lead"] = await db.leads.find_one({"id": q["lead_id"]}, {"_id": 0})
    if q.get("customer_id"):
        q["customer"] = await db.customers.find_one({"id": q["customer_id"]}, {"_id": 0})
    if q.get("project_id"):
        q["project"] = await db.projects.find_one({"id": q["project_id"]}, {"_id": 0})
    
    return q
```

---

### 2.4 GET /quotations/{id}/pdf (PDF Generation) - MISSING

**Current State:** PDF generation code exists in server.py (lines 2960-3600+) but **no endpoint exposes it**.

**Proposed Implementation:**
```python
@api.get("/quotations/{quote_id}/pdf")
async def get_quotation_pdf(quote_id: str, user: dict = Depends(get_current_user)):
    q = await db.quotations.find_one({"id": quote_id}, {"_id": 0})
    if not q:
        raise HTTPException(status_code=404, detail="Quotation not found")
    
    # Permission check (same as get_quotation)
    lead = await db.leads.find_one({"id": q["lead_id"]}, {"_id": 0, "assigned_to": 1})
    if not is_admin_role(user) and lead and lead.get("assigned_to") != user["id"]:
        raise HTTPException(status_code=403, detail="Not assigned to you")
    
    # Generate PDF using existing _build_quotation_pdf function
    pdf_bytes = await _build_quotation_pdf(q, db)
    
    return StreamingResponse(
        io.BytesIO(pdf_bytes),
        media_type="application/pdf",
        headers={"Content-Disposition": f'inline; filename="{q["quote_no"]}.pdf"'}
    )
```

**Note:** The `_build_quotation_pdf` function exists but needs to be async and accept `db` parameter.

---

### 2.5 PATCH /quotations/{id} (Update) - MISSING

**Required For:** Edit quotation flow

**Proposed Implementation:**
```python
class QuotationUpdate(BaseModel):
    template_type: Optional[str] = None
    items: Optional[List[QuotationLine]] = None
    shipping_charges: Optional[float] = None
    installation_charges: Optional[float] = None
    amc_charges: Optional[float] = None
    valid_until: Optional[datetime] = None
    terms: Optional[str] = None
    executive_summary: Optional[str] = None
    status: Optional[str] = None  # Only for admin/approval flow

@api.patch("/quotations/{quote_id}")
async def update_quotation(quote_id: str, payload: QuotationUpdate, user: dict = Depends(get_current_user)):
    q = await db.quotations.find_one({"id": quote_id}, {"_id": 0})
    if not q:
        raise HTTPException(status_code=404, detail="Quotation not found")
    
    # Permission check
    lead = await db.leads.find_one({"id": q["lead_id"]}, {"_id": 0, "assigned_to": 1})
    if not is_admin_role(user) and lead and lead.get("assigned_to") != user["id"]:
        raise HTTPException(status_code=403, detail="Not assigned to you")
    
    # Only allow updates if status is draft or under_review
    if q.get("status") not in ("draft", "under_review"):
        raise HTTPException(status_code=409, detail="Cannot modify quotation in current status")
    
    # Recompute totals if items changed
    update_data = payload.model_dump(exclude_unset=True)
    if "items" in update_data:
        subtotal, tax, total = _compute_totals(
            [QuotationLine(**i) for i in update_data["items"]],
            update_data.get("shipping_charges", q.get("shipping_charges", 0)),
            update_data.get("installation_charges", q.get("installation_charges", 0)),
            update_data.get("amc_charges", q.get("amc_charges", 0))
        )
        update_data["subtotal"] = subtotal
        update_data["tax"] = tax
        update_data["total"] = total
    
    update_data["updated_at"] = datetime.now(timezone.utc).isoformat()
    await db.quotations.update_one({"id": quote_id}, {"$set": update_data})
    
    # Return updated quotation
    updated = await db.quotations.find_one({"id": quote_id}, {"_id": 0})
    return updated
```

---

## 3. RELATED CATALOGUE ENDPOINTS

### 3.1 GET /products

**Current Implementation:** Lines 4331-4370

**Issues:**
| Issue | Location | Impact |
|-------|----------|--------|
| Filters by `brand` (string name) not `brand_id` | Line 4348-4349 | Works if product.body.brand matches brand.name |
| Search uses `$regex` on multiple fields | Lines 4352-4362 | OK but could use expression indexes |
| Brand permission filter uses `brand` string | Line 4368 | OK |

**Frontend Expectation (QuotationBuilder.js):**
```javascript
// Calls: api.get("/products") with no params
// Then filters client-side: products.filter(p => p.brand === activeBrand)
```

**Problem:** Frontend does client-side brand filtering. Should use server-side filter.

**Fix:** Frontend should call `api.get("/products", {params: {brand: activeBrand}})`

---

### 3.2 GET /packages

**Current Implementation:** Lines 5261-5284

**Issues:**
| Issue | Location | Impact |
|-------|----------|--------|
| Filters by `brand` (string name) | Line 5264-5265 | Same as products |
| Enriches items with product data | Lines 5273-5279 | N+1 query problem (one query per package item) |
| Computes `estimated_total` and `display_price` | Lines 5280-5283 | Good but should be cached |

**Frontend Expectation:**
```javascript
// Calls: api.get("/packages") with no params
// Then filters client-side: packages.filter(p => p.brand === activeBrand)
```

**Fix:** 
1. Frontend should use server-side brand filter
2. Optimize enrichment with batch query

---

### 3.3 GET /leads (Used for Client Selection)

**Current Implementation:** Not shown but exists

**Frontend Usage:** QuotationBuilder.js line 63
```javascript
api.get("/leads")  // Returns all leads
```

**Issues:**
- Returns ALL leads (no pagination)
- No search parameter support visible
- Frontend does client-side search (`leadQuery` filter)

**Required Enhancement:** Add search, pagination, and include `customer_id` for lead→customer linking.

---

## 4. AUTHENTICATION & AUTHORIZATION

### Current Auth Flow

```
Frontend (localStorage "hai_token")
    │
    ├── api.interceptors.request → adds Authorization: Bearer <token>
    │
    ▼
Backend (get_current_user)
    │
    ├── Decodes JWT
    │
    ├── Fetches user from db.users
    │
    ├── Checks is_active
    │
    └── Returns user dict with role, id, name, email
```

### Permission System

```python
# server.py lines 308-337
def require_permission(module: str, action: str = "manage"):
    # Checks perms.has_permission(role_permissions, module, action)
    # Super admin bypasses all checks
    # Admin roles get backstop for settings/system/users/admins/roles
```

### Quotation-Specific Permissions

| Action | Current Check | Required Module/Action |
|--------|---------------|------------------------|
| Create quotation | `get_current_user` + lead assignment check | `quotations.manage` |
| List quotations | ❌ MISSING ENDPOINT | `quotations.view` |
| View quotation | ❌ MISSING ENDPOINT | `quotations.view` |
| Update quotation | ❌ MISSING ENDPOINT | `quotations.manage` |
| Delete quotation | ❌ MISSING ENDPOINT | `quotations.manage` |
| Approve quotation | `get_current_user` + lead assignment | `quotations.approve` (not defined) |
| Share quotation | `get_current_user` + lead assignment | `quotations.share` (not defined) |
| Generate PDF | ❌ MISSING ENDPOINT | `quotations.view` |

**Gap:** No `quotations` module in permissions system. Need to add to `permissions.py`.

---

## 5. DATA VALIDATION GAPS

### Missing Validations

| Endpoint | Missing Validation | Risk |
|----------|-------------------|------|
| POST /quotations | `lead_id` exists & accessible | Creates orphaned quotation |
| POST /quotations | `product_id` in items references valid product | Invalid product references |
| POST /quotations | `pricing_tier` in valid set | Wrong pricing applied |
| POST /quotations | `tax_pct` matches GST config | Tax calculation errors |
| POST /quotations | `customer_id`/`project_id` valid if provided | Broken relationships |
| POST /packages | `items[].product_id` references valid products | Broken package items |
| PUT /products | `brand_id` references valid brand | Orphaned products |
| PUT /products | `category_id` references valid category | Broken taxonomy |

### Proposed Validation Middleware

```python
async def validate_quotation_items(items: List[QuotationLine], db) -> List[str]:
    """Validate all product_ids exist. Returns list of valid product_ids."""
    product_ids = [i.product_id for i in items if i.product_id]
    if not product_ids:
        return []
    
    # Batch fetch
    products = await db.products.find(
        {"id": {"$in": product_ids}}, 
        {"_id": 0, "id": 1, "brand": 1, "name": 1, "unit_price": 1, "dealer_price": 1, "distributor_price": 1}
    ).to_list(len(product_ids))
    
    found_ids = {p["id"] for p in products}
    missing = set(product_ids) - found_ids
    if missing:
        raise HTTPException(status_code=422, detail=f"Products not found: {missing}")
    
    return products  # Return enriched for price verification
```

---

## 6. RESPONSE SHAPE CONSISTENCY

### Current Inconsistencies

| Endpoint | Response Wrapper | Example |
|----------|------------------|---------|
| POST /quotations | Raw object | `{ "id": "...", "quote_no": "...", ... }` |
| POST /quotations/{id}/duplicate | Raw object | `{ "id": "...", "quote_no": "...", ... }` |
| POST /quotations/{id}/share | `{ ok, channel, ... }` | `{ "ok": true, "channel": "link", "share_token": "...", "public_url": "..." }` |
| POST /quotations/{id}/approval | Raw object | `{ "id": "...", "status": "accepted", ... }` |
| GET /public/quotation/{token} | Raw object (subset) | `{ "quote_no": "...", "items": [...], "total": 100000 }` |
| GET /products | Array of objects | `[{ "id": "...", "name": "...", ... }]` |
| GET /packages | Array of objects (enriched) | `[{ "id": "...", "items": [{ "product": {...}, "qty": 1 }], ... }]` |

### Standardized Response Format (Recommended)

```python
# Success
{
    "success": true,
    "data": { ... },           # Single object
    # OR
    "data": [ ... ],           # Array
    "meta": {                  # Optional pagination, totals
        "total": 100,
        "limit": 50,
        "offset": 0
    }
}

# Error
{
    "success": false,
    "error": {
        "code": "VALIDATION_ERROR",
        "message": "Human readable message",
        "details": { "field": "product_id", "issue": "not found" }
    }
}
```

---

## 7. CORS & SECURITY

### Current CORS Configuration (server.py)

```python
CORS_ORIGINS = os.environ.get("CORS_ORIGINS", "http://localhost:3080")
# Applied in FastAPI middleware
```

### Security Headers Missing

| Header | Status | Recommendation |
|--------|--------|----------------|
| `X-Content-Type-Options: nosniff` | ❌ | Add via middleware |
| `X-Frame-Options: DENY` | ❌ | Add via middleware |
| `Referrer-Policy: strict-origin-when-cross-origin` | ❌ | Add via middleware |
| `Content-Security-Policy` | ❌ | Define for API |

---

## 8. API TESTING CHECKLIST

### Quotation Endpoints

| Test Case | Endpoint | Expected | Status |
|-----------|----------|----------|--------|
| Create valid quotation | POST /quotations | 201 + quotation | 📋 PENDING |
| Create with invalid lead_id | POST /quotations | 404 | 📋 PENDING |
| Create with invalid product_id | POST /quotations | 422 | 📋 PENDING |
| List quotations (admin) | GET /quotations | 200 + array | ❌ MISSING |
| List quotations (sales) | GET /quotations | 200 + filtered | ❌ MISSING |
| Get single quotation | GET /quotations/{id} | 200 + object | ❌ MISSING |
| Get non-existent quotation | GET /quotations/{id} | 404 | ❌ MISSING |
| Update quotation (draft) | PATCH /quotations/{id} | 200 + updated | ❌ MISSING |
| Update quotation (accepted) | PATCH /quotations/{id} | 409 | ❌ MISSING |
| Delete quotation | DELETE /quotations/{id} | 204 | ❌ MISSING |
| Duplicate quotation | POST /quotations/{id}/duplicate | 201 + new quote | 📋 PENDING |
| Share via link | POST /quotations/{id}/share | 200 + token | 📋 PENDING |
| Share via email | POST /quotations/{id}/share | 200 + sent | 📋 PENDING |
| Approve quotation | POST /quotations/{id}/approval | 200 + accepted | 📋 PENDING |
| Generate PDF | GET /quotations/{id}/pdf | 200 + PDF | ❌ MISSING |
| Public view | GET /public/quotation/{token} | 200 + public data | 📋 PENDING |

### Catalogue Endpoints

| Test Case | Endpoint | Expected | Status |
|-----------|----------|----------|--------|
| List products (no filter) | GET /products | 200 + all products | 📋 PENDING |
| List products (brand filter) | GET /products?brand=L-Acoustics | 200 + filtered | 📋 PENDING |
| List products (search) | GET /products?search=K2 | 200 + matches | 📋 PENDING |
| Get single product | GET /products/{id} | 200 + enriched | 📋 PENDING |
| List packages (brand filter) | GET /packages?brand=L-Acoustics | 200 + enriched | 📋 PENDING |
| Create package | POST /packages | 201 + package | 📋 PENDING |

---

## 9. FRONTEND-BACKEND CONTRACT MISMATCHES

| Frontend Expects | Backend Provides | Fix Location |
|------------------|------------------|--------------|
| `customer_id` in quotation create | Not accepted | Add to `QuotationCreate` model |
| `project_id` in quotation create | Not accepted | Add to `QuotationCreate` model |
| Server-side brand filter for products | Client-side only | Frontend: add `brand` param to API call |
| Server-side brand filter for packages | Client-side only | Frontend: add `brand` param to API call |
| Pagination for leads/products | Returns all | Backend: add `limit`, `offset` params |
| Search parameter for leads | Client-side filter | Backend: add `search` param to `/leads` |
| Real stock from inventory | Fake `stock` field | Backend: enrich products with inventory count |
| GST rate from config | Hardcoded 18% | Backend: fetch from `gst_config` |
| Dealer/Distributor prices | Null in seed data | Seed: populate `dealer_price`, `distributor_price` |

---

## 10. CONCLUSION

The API layer has **solid foundations** but **critical gaps** for a production quotation engine:

1. **3 missing endpoints** (list, get, pdf) block the edit/manage workflow
2. **No permission module** for quotations in RBAC system
3. **Client-side filtering** where server-side is needed (performance)
4. **Missing validations** create data integrity risks
5. **Inconsistent response formats** complicate frontend error handling
6. **N+1 query problem** in package enrichment

**Priority Fixes:**
1. Implement GET /quotations, GET /quotations/{id}, GET /quotations/{id}/pdf
2. Add `quotations` module to permissions.py
3. Add server-side brand/search/pagination to /products, /packages, /leads
4. Add validation for product_id, customer_id, project_id in quotation create
5. Standardize response format across all endpoints

**Estimated Effort:** 1.5 days for backend API fixes.