#!/usr/bin/env bash
# 调用 Suno 官方 MCP 工具：suno-call.sh <tool-name> <json-args>
# 自动用 refresh_token 续期并回写 ~/.pi/agent/mcp-auth.json（与 pi 共用凭证）。
set -uo pipefail
TOOL="$1"
ARGS="${2:-{\}}"
PROXY="http://127.0.0.1:1087"
BASE="https://api.suno.com/mcp"
AUTH_FILE="$HOME/.pi/agent/mcp-auth.json"
UA="Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"

need_refresh() {
python3 - <<'PY'
import json, os, time
p = os.path.expanduser('~/.pi/agent/mcp-auth.json')
d = json.load(open(p))
e = [v for v in d.values() if isinstance(v, dict) and v.get('serverUrl') == 'https://api.suno.com/mcp'][0]
exp = e.get('tokensExpireAt', 0)
raise SystemExit(0 if (not exp or int(time.time()*1000) >= exp - 60000) else 1)
PY
}

if need_refresh; then
  ENDPOINT=$(python3 -c "
import json,os
d=json.load(open(os.path.expanduser('~/.pi/agent/mcp-auth.json')))
e=[v for v in d.values() if isinstance(v,dict) and v.get('serverUrl')=='https://api.suno.com/mcp'][0]
print(e['discovery']['authorizationServerMetadata']['token_endpoint'])
")
  RT=$(python3 -c "
import json,os
p=os.path.expanduser('~/.pi/agent/mcp-auth.json')
d=json.load(open(p))
e=[v for v in d.values() if isinstance(v,dict) and v.get('serverUrl')=='https://api.suno.com/mcp'][0]
print(e['tokens']['refresh_token'])
")
  CID=$(python3 -c "
import json,os,base64
p=os.path.expanduser('~/.pi/agent/mcp-auth.json')
d=json.load(open(p))
e=[v for v in d.values() if isinstance(v,dict) and v.get('serverUrl')=='https://api.suno.com/mcp'][0]
at=e['tokens']['access_token']
pl=at.split('.')[1]; pl+='='*(-len(pl)%4)
print(json.loads(base64.urlsafe_b64decode(pl)).get('client_id',''))
")
  RESP=$(curl -s --max-time 30 -x "$PROXY" "$ENDPOINT" \
    -H "User-Agent: $UA" \
    -H "Content-Type: application/x-www-form-urlencoded" \
    --data-urlencode "grant_type=refresh_token" \
    --data-urlencode "refresh_token=$RT" \
    ${CID:+--data-urlencode "client_id=$CID"})
  if echo "$RESP" | grep -q access_token; then
    echo "$RESP" | python3 -c "
import json,sys,os,time
new=json.load(sys.stdin)
p=os.path.expanduser('~/.pi/agent/mcp-auth.json')
d=json.load(open(p))
k=next(k for k,v in d.items() if isinstance(v,dict) and v.get('serverUrl')=='https://api.suno.com/mcp')
e=d[k]; t=e['tokens']
for f in ('access_token','token_type','expires_in','scope','refresh_token'):
    if f in new: t[f]=new[f]
e['tokens']=t
e['tokensExpireAt']=int(time.time()*1000)+int(new.get('expires_in',900))*1000
d[k]=e
tmp=p+'.tmp'
open(tmp,'w').write(json.dumps(d))
os.chmod(tmp,0o600); os.replace(tmp,p)
print('[suno-call] token refreshed', file=sys.stderr)
"
  else
    echo "[suno-call] 刷新失败，需要重新登录：bash scripts/suno-proxy.sh pi mcp login suno" >&2
    echo "$RESP" | head -c 200 >&2; echo >&2
  fi
fi

TOKEN=$(python3 -c "
import json,os
d=json.load(open(os.path.expanduser('~/.pi/agent/mcp-auth.json')))
print([v for v in d.values() if isinstance(v,dict) and v.get('serverUrl')=='https://api.suno.com/mcp'][0]['tokens']['access_token'])
")

BODY=$(python3 -c "
import json,sys
print(json.dumps({'jsonrpc':'2.0','id':1,'method':'tools/call','params':{'name':sys.argv[1],'arguments':json.loads(sys.argv[2])}}))
" "$TOOL" "$ARGS")

curl -s --max-time 180 -x "$PROXY" "$BASE" \
  -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" \
  -H "Accept: application/json, text/event-stream" \
  --data-binary "$BODY"