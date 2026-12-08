# TEAM API AUDIT REPORT

**Project:** Hi-Tech AVL CRM — Employee Directory & Roles Module  
**Date:** 2026-12-08  
**Backend:** FastAPI + asyncpg + PostgreSQL  
**Base URL:** `/api`

---

## EXECUTIVE SUMMARY

The backend has 12 working endpoints for users and roles, but is **missing 5 critical endpoints** for the Team module: departments listing, employee profile, role-to-users assignment, pagination on user list, and server-side search/filter. The `UserCreate` and `UserUpdate` models are missing `employee_id`, `reporting_manager`, and `is_active` fields.

---

## 1. EXISTING ENDPOINTS INVENTORY

### User Management Endpoints

| # | Endpoint | Method | Line | Status | Auth | Purpose |
|---|----------|--------|------|--------|------|---------|
| 1 | `/users/roster` | GET | 1472 | ✅ WORKS | Any user | Minimal id→name lookup (no emails/roles) |
| 2 | `/users` | GET | 1478 | ✅ WORKS | `require_admin` | List all users (no pagination, no search) |
| 3 | `/users` | POST | 1483 | ✅ WORKS | `require_user_manager` | Create user |
| 4 | `/users/{id}` | PATCH | 1529 | ✅ WORKS | `require_user_manager` | Update user fields |
| 5 | `/users/{id}/deactivate` | POST | 1595 | ✅ WORKS | `require_user_manager` | Deactivate user |
| 6 | `/users/{id}/reactivate` | POST | 1625 | ✅ WORKS | `require_user_manager` | Reactivate user |
| 7 | `/users/{id}/send-welcome-email` | POST | 1643 | ✅ WORKS | `require_admin` | Send onboarding email |
| 8 | `/users/{id}` | DELETE | 1709 | ✅ WORKS | `require_user_manager` | Delete/deactivate user |

### Role Management Endpoints

| # | Endpoint | Method | Line | Status | Auth | Purpose |
|---|----------|--------|------|--------|------|---------|
| 9 | `/roles` | GET | 1758 | ✅ WORKS | Any user | List all roles |
| 10 | `/roles` | POST | 1763 | ✅ WORKS | `require_superadmin` | Create custom role |
| 11 | `/roles/{id}` | PATCH | 1784 | ✅ WORKS | `require_superadmin` | Update role |
| 12 | `/roles/{id}` | DELETE | 1812 | ✅ WORKS | `require_superadmin` | Delete/deactivate role |

### Permission Endpoints

| # | Endpoint | Method | Line | Status | Auth | Purpose |
|---|----------|--------|------|--------|------|---------|
| 13 | `/permissions` | GET | 1846 | ✅ WORKS | Any user | List permission vocabulary + user's held permissions |

---

## 2. MISSING ENDPOINTS

| # | Endpoint | Method | Priority | Purpose | Request/Response |
|---|----------|--------|----------|---------|------------------|
| 14 | `/departments` | GET | 🔴 CRITICAL | List all departments | Query: none → Response: `{ departments: [...] }` |
| 15 | `/departments` | POST | 🔴 CRITICAL | Create department | Body: `{ name, description }` → Response: department object |
| 16 | `/users/{id}/profile` | GET | 🔴 CRITICAL | View detailed employee profile | Path: user id → Response: full user object with role details |
| 17 | `/roles/{id}/users` | GET | 🟡 HIGH | List employees assigned to a role | Path: role id → Response: `{ users: [...] }` |
| 18 | `/users` | GET | 🟡 HIGH | Add pagination & server-side filter | Query: `limit`, `offset`, `search`, `department`, `role`, `is_active` |

---

## 3. ENDPOINT DETAIL ANALYSIS

### 3.1 GET /users — List Users

**Current Implementation (line 1478):**
```python
@api.get("/users")
async def list_users(_: dict = Depends(require_admin)):
    docs = await db.users.find({}, {"_id": 0, "password_hash": 0}).to_list(500)
    return docs
```

**Issues:**
- ❌ No pagination — returns all 500 records at once
- ❌ No server-side search — frontend does client-side filtering
- ❌ No department filter parameter
- ❌ No role filter parameter
- ❌ No is_active filter parameter
- ❌ No sorting options

**Required Enhancement:**
```python
@api.get("/users")
async def list_users(
    user: dict = Depends(require_admin),
    limit: int = 50,
    offset: int = 0,
    search: Optional[str] = None,
    department: Optional[str] = None,
    role: Optional[str] = None,
    is_active: Optional[bool] = None
):
    q = {}
    if search:
        term = re.escape(str(search)[:80])
        q["$or"] = [
            {"name": {"$regex": term, "$options": "i"}},
            {"email": {"$regex": term, "$options": "i"}},
            {"extension": {"$regex": term, "$options": "i"}},
            {"phone": {"$regex": term, "$options": "i"}},
            {"department": {"$regex": term, "$options": "i"}},
            {"designation": {"$regex": term, "$options": "i"}},
        ]
    if department:
        q["department"] = department
    if role:
        q["role"] = role
    if is_active is not None:
        q["is_active"] = is_active
    
    total = await db.users.count_documents(q)
    docs = await db.users.find(q, {"_id": 0, "password_hash": 0}).skip(offset).limit(limit).to_list(limit)
    return {"users": docs, "total": total, "limit": limit, "offset": offset}
```

### 3.2 POST /users — Create User

**Current Model (UserCreate):**
```python
class UserCreate(BaseModel):
    name: str
    email: EmailStr
    password: str
    role: str = "sales"
    department: Optional[str] = "Sales"
    designation: Optional[str] = "Staff"
    phone: Optional[str] = None
    extension: Optional[str] = None
    allowed_brands: Optional[List[str]] = None
```

**Missing Fields:**
- `employee_id: Optional[str]` — unique employee identifier
- `reporting_manager: Optional[str]` — manager's user id
- `is_active: Optional[bool]` — account status

**Required Enhancement:**
```python
class UserCreate(BaseModel):
    name: str
    email: EmailStr
    password: str
    role: str = "sales"
    department: Optional[str] = "Sales"
    designation: Optional[str] = "Staff"
    phone: Optional[str] = None
    extension: Optional[str] = None
    allowed_brands: Optional[List[str]] = None
    employee_id: Optional[str] = None
    reporting_manager: Optional[str] = None
    is_active: Optional[bool] = True
```

### 3.3 PATCH /users/{id} — Update User

**Current Model (UserUpdate):** Same missing fields as UserCreate.

**Required Enhancement:** Add `employee_id`, `reporting_manager`, `is_active` fields.

### 3.4 GET /roles/{id}/users — Missing Endpoint

**Purpose:** List all employees assigned to a specific role, used by the Role Management Matrix to show assigned employees per role card.

**Implementation:**
```python
@api.get("/roles/{role_id}/users")
async def get_role_users(role_id: str, user: dict = Depends(get_current_user)):
    role = await db.roles.find_one({"id": role_id}, {"_id": 0})
    if not role:
        raise HTTPException(status_code=404, detail="Role not found")
    
    role_name = role.get("name")
    users = await db.users.find(
        {"role": role_name}, 
        {"_id": 0, "password_hash": 0}
    ).to_list(500)
    return {"role": role, "users": users, "count": len(users)}
```

### 3.5 GET /departments — Missing Endpoint

**Purpose:** List departments dynamically from the database instead of the hardcoded array in Team.js.

**Implementation:**
```python
@api.get("/departments")
async def list_departments(user: dict = Depends(get_current_user)):
    docs = await db.departments.find(
        {"is_active": {"$ne": False}}, 
        {"_id": 0}
    ).sort("name", 1).to_list(200)
    return docs

@api.post("/departments", status_code=201)
async def create_department(payload: DepartmentCreate, user: dict = Depends(require_superadmin)):
    # Check for duplicate name
    existing = await db.departments.find_one({"name": payload.name})
    if existing:
        raise HTTPException(status_code=400, detail="Department already exists")
    
    dept = {
        "id": str(uuid.uuid4()),
        "name": payload.name,
        "description": payload.description or "",
        "is_active": True,
        "created_at": datetime.now(timezone.utc).isoformat(),
        "updated_at": datetime.now(timezone.utc).isoformat()
    }
    await db.departments.insert_one(dept)
    dept.pop("_id", None)
    return dept
```

### 3.6 GET /users/{id}/profile — Missing Endpoint

**Purpose:** View detailed employee profile including role details, brand access, and activity summary.

**Implementation:**
```python
@api.get("/users/{user_id}/profile")
async def get_user_profile(user_id: str, user: dict = Depends(require_admin)):
    target = await db.users.find_one({"id": user_id}, {"_id": 0, "password_hash": 0})
    if not target:
        raise HTTPException(status_code=404, detail="User not found")
    
    # Enrich with role details
    role = await db.roles.find_one({"name": target.get("role")}, {"_id": 0})
    if role:
        target["role_details"] = role
    
    # Enrich with manager info if reporting_manager is set
    if target.get("reporting_manager"):
        manager = await db.users.find_one(
            {"id": target["reporting_manager"]},
            {"_id": 0, "id": 1, "name": 1, "email": 1}
        )
        if manager:
            target["reporting_manager_details"] = manager
    
    # Count direct reports
    direct_reports = await db.users.count_documents(
        {"reporting_manager": user_id}
    )
    target["direct_reports_count"] = direct_reports
    
    return target
```

---

## 4. REQUEST/RESPONSE FORMAT ANALYSIS

### Current Response Formats

| Endpoint | Response Format | Issue |
|----------|----------------|-------|
| GET /users | Array of user objects | No pagination metadata |
| POST /users | Single user object (without password_hash) | ✅ Correct |
| PATCH /users/{id} | Single user object | ✅ Correct |
| GET /roles | Array of role objects | No user count per role |
| POST /roles | Single role object | ✅ Correct |
| GET /permissions | `{ role, is_super_admin, modules, granted }` | ✅ Correct |

### Required Response Format Changes

| Endpoint | Current | Required |
|----------|---------|----------|
| GET /users | `[user, user, ...]` | `{ users: [...], total: N, limit: L, offset: O }` |
| GET /roles | `[role, role, ...]` | `[role, role, ...]` + include `user_count` per role |
| GET /users/{id}/profile | N/A | Full user object with enrichments |

---

## 5. AUTHENTICATION & AUTHORIZATION

### Current Auth Dependencies

| Dependency | Purpose | Used By |
|------------|---------|---------|
| `get_current_user` | Extract JWT, validate, fetch user | All public endpoints |
| `require_admin` | Check admin role (admin, superadmin, management) | `/users` list, delete |
| `require_user_manager` | Check users.manage permission | `/users` create, update, deactivate, reactivate, delete |
| `require_superadmin` | Check superadmin role only | `/roles` create, update, delete |

### Permission Gaps

| Action | Required Permission | Current Check | Gap |
|--------|-------------------|---------------|-----|
| List departments | departments.view | None (endpoint missing) | ❌ |
| Create department | departments.manage | None (endpoint missing) | ❌ |
| View user profile | users.view | `require_admin` | ✅ |
| View role users | users.view | None (endpoint missing) | ❌ |
| Create user | users.manage | `require_user_manager` | ✅ |
| Update user | users.manage | `require_user_manager` | ✅ |
| Deactivate user | users.manage | `require_user_manager` | ✅ |
| Create role | roles.manage | `require_superadmin` | ✅ |

---

## 6. DATA VALIDATION GAPS

| Endpoint | Missing Validation | Risk |
|----------|-------------------|------|
| POST /users | `employee_id` uniqueness | Duplicate employee IDs |
| POST /users | `reporting_manager` references valid user | Orphaned manager references |
| POST /users | `department` exists in departments table | Invalid department values |
| POST /roles | Role name uniqueness | ✅ Already validated |
| PATCH /users/{id} | Cannot deactivate last superadmin | ⚠️ Partially handled |

---

## 7. CORS & SECURITY

| Setting | Status | Notes |
|---------|--------|-------|
| CORS origins | ✅ Configured via `CORS_ORIGINS` env var | |
| Password exposure | ✅ `password_hash` excluded from responses | |
| Temp password in welcome email | ⚠️ Included in email body | Security risk if email intercepted |
| SQL injection | ✅ Parameterized queries via pgdb | |
| JWT validation | ✅ `get_current_user` dependency | |

---

## 8. API TESTING CHECKLIST

| Test | Endpoint | Expected | Status |
|------|----------|----------|--------|
| List users (no auth) | GET /users | 401 | 📋 PENDING |
| List users (admin) | GET /users | 200 + array | 📋 PENDING |
| List users with pagination | GET /users?limit=10&offset=0 | 200 + paginated | ❌ MISSING |
| List users with search | GET /users?search=john | 200 + filtered | ❌ MISSING |
| List users by department | GET /users?department=Sales | 200 + filtered | ❌ MISSING |
| Create user | POST /users | 201 + user | 📋 PENDING |
| Create user (duplicate email) | POST /users | 400 | 📋 PENDING |
| Get user profile | GET /users/{id}/profile | 200 + profile | ❌ MISSING |
| List departments | GET /departments | 200 + array | ❌ MISSING |
| Create department | POST /departments | 201 + dept | ❌ MISSING |
| List role users | GET /roles/{id}/users | 200 + users | ❌ MISSING |
| List roles | GET /roles | 200 + array | 📋 PENDING |
| Create role | POST /roles | 201 + role | 📋 PENDING |
| Update role | PATCH /roles/{id} | 200 + role | 📋 PENDING |
| Delete role | DELETE /roles/{id} | 200 + result | 📋 PENDING |
| List permissions | GET /permissions | 200 + modules | 📋 PENDING |
| Deactivate user | POST /users/{id}/deactivate | 200 + result | 📋 PENDING |
| Reactivate user | POST /users/{id}/reactivate | 200 + result | 📋 PENDING |

---

## 9. CONCLUSION

The API layer has working CRUD for users and roles but requires **5 new endpoints** and **model enhancements** to support the complete Team module:

1. **Immediate:** Add `/departments` GET/POST endpoints
2. **Immediate:** Add `/users/{id}/profile` GET endpoint
3. **Immediate:** Add `/roles/{id}/users` GET endpoint
4. **High:** Add pagination and server-side search to `/users` GET
5. **High:** Enhance `UserCreate`/`UserUpdate` models with `employee_id`, `reporting_manager`, `is_active`