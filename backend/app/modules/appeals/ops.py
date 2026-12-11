from __future__ import annotations

import uuid
from typing import Any

from fastapi import APIRouter, Depends, Query
from fastapi.responses import HTMLResponse
from sqlalchemy.orm import Session

from app.core.errors import ApiError
from app.db.session import get_db
from app.modules.appeals import service
from app.modules.appeals.models import Appeal
from app.modules.appeals.router import require_admin

router = APIRouter(tags=["ops"])


@router.get("/api/v1/ops/appeals")
def review_queue(
    status: str | None = Query(
        default=None, pattern="^(submitted|reviewing|upheld|corrected|closed)$"
    ),
    page: int = Query(default=1, ge=1),
    page_size: int = Query(default=20, ge=1, le=50),
    _: str = Depends(require_admin),
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    return service.list_appeals(db, status=status, page=page, page_size=page_size)


@router.get("/api/v1/ops/appeals/{appeal_id}")
def review_detail(
    appeal_id: uuid.UUID,
    _: str = Depends(require_admin),
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    appeal = db.get(Appeal, appeal_id)
    if appeal is None:
        raise ApiError("NOT_FOUND", 404, "申诉不存在")
    return service.appeal_admin_view(db, appeal, include_reviews=True)


_ADMIN_PAGE = """<!doctype html>
<html lang="zh-CN"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width">
<title>知止 · 申诉复核</title><style>
:root{font-family:system-ui,-apple-system,sans-serif;color:#172033;background:#f4f6fb}body{margin:0}
main{max-width:1180px;margin:auto;padding:28px}h1{font-size:24px}button,select,input,textarea{font:inherit}
button{border:0;border-radius:8px;background:#485cc7;color:white;padding:9px 14px;cursor:pointer}
button.secondary{background:#e4e8f4;color:#263456}.panel{background:white;border-radius:14px;padding:18px;margin:14px 0;box-shadow:0 4px 20px #2432580c}
.auth{display:grid;grid-template-columns:1fr 1fr auto;gap:10px}.auth input,select,textarea{padding:9px;border:1px solid #ccd3e3;border-radius:8px}
.toolbar{display:flex;gap:12px;align-items:center}.item{border-top:1px solid #e8ebf2;padding:16px 0}.meta{color:#68738a;font-size:13px;line-height:1.7}
.actions{display:flex;gap:8px;margin-top:10px}.evidence{white-space:pre-wrap;background:#f6f8fc;padding:12px;border-radius:8px;font-size:12px;max-height:300px;overflow:auto}
#error{color:#b42318;min-height:24px}@media(max-width:700px){.auth{grid-template-columns:1fr}main{padding:14px}}
</style></head><body><main><h1>知止 · 申诉复核</h1>
<section class="panel auth"><input id="token" type="password" autocomplete="off" placeholder="管理员令牌（仅保留在当前页面内存）">
<input id="actor" autocomplete="off" placeholder="操作者标识，例如 reviewer@example.com"><button id="connect">连接复核队列</button></section>
<section class="panel toolbar"><label>状态 <select id="status"><option value="submitted">待复核</option><option value="">全部</option><option value="corrected">已纠正</option><option value="upheld">已维持</option></select></label>
<button class="secondary" id="refresh">刷新</button><span id="count" class="meta"></span></section><div id="error" role="alert"></div><section id="items" class="panel">请输入凭据后加载。</section></main>
<script>
let adminToken='';let actor='';let appeals=[];
const el=id=>document.getElementById(id);
async function request(path,options={}){const response=await fetch(path,{...options,headers:{'Content-Type':'application/json','X-Admin-Token':adminToken,'X-Admin-Actor':actor,...options.headers}});const data=await response.json();if(!response.ok)throw new Error(data.error?.message||'请求失败');return data}
function node(tag,text,className){const n=document.createElement(tag);if(text!==undefined)n.textContent=text;if(className)n.className=className;return n}
function render(){const root=el('items');root.replaceChildren();el('count').textContent=`共 ${appeals.length} 条（当前页）`;if(!appeals.length){root.append(node('p','当前筛选下没有申诉。'));return}for(const appeal of appeals){const item=node('article',undefined,'item');item.append(node('strong',`${appeal.reason} · ${appeal.status}`));item.append(node('div',`申诉 ${appeal.appeal_id} · 用户 ${appeal.user_id}`,'meta'));item.append(node('div',appeal.note||'用户未补充说明'));if(appeal.evidence){const e=appeal.evidence;item.append(node('div',`${e.app_token} · ${e.category} · 扣除 ${e.deducted_amount} 光子 · 规则 ${e.rule_version}`,'meta'))}if(appeal.review_result)item.append(node('div',`复核说明：${appeal.review_result}`));if(['submitted','reviewing'].includes(appeal.status)){const actions=node('div',undefined,'actions');const correct=node('button','纠正并返还');const uphold=node('button','维持原扣除','secondary');correct.onclick=()=>resolve(appeal.appeal_id,'corrected');uphold.onclick=()=>resolve(appeal.appeal_id,'upheld');const detail=node('button','证据与审计','secondary');detail.onclick=()=>showDetail(appeal.appeal_id,item);actions.append(correct,uphold,detail);item.append(actions)}root.append(item)}}
async function load(){el('error').textContent='';try{const status=el('status').value;const data=await request(`/api/v1/ops/appeals?page_size=50${status?`&status=${status}`:''}`);appeals=data.items;render()}catch(e){el('error').textContent=e.message}}
async function resolve(id,decision){const note=prompt('请输入复核说明（必填，写入审计记录）');if(!note)return;try{await request(`/api/v1/appeals/${id}/resolve`,{method:'POST',body:JSON.stringify({decision,note})});await load()}catch(e){el('error').textContent=e.message}}
async function showDetail(id,item){try{const data=await request(`/api/v1/ops/appeals/${id}`);const old=item.querySelector('.evidence');if(old)old.remove();item.append(node('pre',JSON.stringify({evidence:data.evidence,reviews:data.reviews},null,2),'evidence'))}catch(e){el('error').textContent=e.message}}
el('connect').onclick=()=>{adminToken=el('token').value;actor=el('actor').value;load()};el('refresh').onclick=load;el('status').onchange=()=>{if(adminToken)load()};
</script></body></html>"""


@router.get("/ops/appeals", response_class=HTMLResponse, include_in_schema=False)
def review_console() -> HTMLResponse:
    return HTMLResponse(
        _ADMIN_PAGE,
        headers={
            "Cache-Control": "no-store",
            "Referrer-Policy": "no-referrer",
            "Content-Security-Policy": (
                "default-src 'self'; style-src 'unsafe-inline'; script-src 'unsafe-inline'; "
                "frame-ancestors 'none'; base-uri 'none'"
            ),
        },
    )
