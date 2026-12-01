import asyncio
import sys
sys.path.append('backend')
from _seed_db import connect_db

async def main():
    pool, db = await connect_db()
    sql = "SELECT count(*) FROM c_leads WHERE (coalesce(body #>> '{interested_in}', '') ~* $1 OR EXISTS (SELECT 1 FROM jsonb_array_elements(CASE WHEN jsonb_typeof(body #> '{interested_in}') = 'array' THEN body #> '{interested_in}' ELSE '[]'::jsonb END) AS e(val) WHERE coalesce(btrim(val::text, '\"'), '') ~* $1))"
    try:
        val = await db.fetchval(sql, 'DiGiCo')
        print('Result:', val)
    except Exception as e:
        import traceback
        traceback.print_exc()
    await pool.close()

asyncio.run(main())
