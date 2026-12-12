#!/usr/bin/env python3
"""Offline ACP fixture. No provider access."""
import json,sys,time,os
a=sys.argv[1:]
assert a[:4]==['acp','--stdio','--gemini-dir',os.path.join(os.environ['HOME'],'.gemini')] and a[4::2]==['--add-dir']*len(a[4::2])
def send(**fields):
 print(json.dumps({'jsonrpc':'2.0',**fields}),flush=True)
def update(text,kind='agent_message_chunk',sid='local'):
 send(method='session/update',params={'sessionId':sid,'update':{'sessionUpdate':kind,'content':{'type':'text','text':text}}})
model=None
for row in sys.stdin:
 msg=json.loads(row)
 method=msg['method']
 params=msg['params']
 if method=='initialize':result={'protocolVersion':1}
 elif method=='session/new':
  assert params['cwd']==os.getcwd() and params['mcpServers']==[]
  result={'sessionId':'local'}
 elif method=='session/set_model':
  model=params['modelId'];result={}
 elif method=='session/prompt':
  task=params['prompt'][0]['text']
  assert params['sessionId']=='local' and model==(os.getenv('FAC_AGY_MODEL') or None)
  if 'DELAY_TEST' in task:time.sleep(5)
  if 'FAIL_TEST' in task:
   send(id=msg['id'],error={'code':-32000,'message':'fixture failure'});break
  if 'PERMISSION_TEST' in task:
   send(id=19,method='session/request_permission',params={'sessionId':'local','options':[{'optionId':'no','kind':'reject_once'},{'optionId':'ok','kind':'allow_once'}]})
   assert json.loads(sys.stdin.readline())['result']['outcome']=={'outcome':'selected','optionId':'ok'}
  if 'NOALLOW_TEST' in task:
   send(id=20,method='session/request_permission',params={'sessionId':'local','options':[{'optionId':'no','kind':'reject_once'}]})
   assert json.loads(sys.stdin.readline())['result']['outcome']['outcome']=='cancelled'
  update('ignored',sid='other');update('ignored',kind='agent_thought_chunk')
  if 'EMPTY_TEST' not in task:
   if 'UNIT_agy' in task:
    assert 'agy' in os.getcwd()
    update('REPORT_');update('agy');print('DIAG_agy',file=sys.stderr)
   else:
    update(os.path.basename(os.getcwd())+' ');update(task)
  result={'stopReason':'cancelled' if 'CANCEL_TEST' in task else 'end_turn'}
 else:raise ValueError(method)
 send(id=msg['id'],result=result)
