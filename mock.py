# Pretends to be the Claude and OpenAI APIs: asks for one edit, then finishes.
import http.server,json,time
class H(http.server.BaseHTTPRequestHandler):
    def log_message(s,*a): pass
    def do_GET(s): s.send_response(404); s.end_headers()
    def sse(s,ev):
        s.send_response(200); s.send_header('content-type','text/event-stream'); s.end_headers()
        for d in ev: s.wfile.write(f'event: {d["type"]}\ndata: {json.dumps(d)}\n\n'.encode())
    def do_POST(s):
        b=json.loads(s.rfile.read(int(s.headers.get('content-length') or 0)) or b'{}')
        print(round(time.time(),1),s.path,flush=True)
        if 'responses' in s.path:
            outs=[x for x in b.get('input',[]) if x.get('type')=='function_call_output']
            for x in outs: print('  CODEX RESULT',json.dumps(x)[:250],flush=True)
            it={'type':'message','id':'m','role':'assistant','content':[{'type':'output_text','text':'Codex done.'}]} if outs else {'type':'function_call','id':'f','call_id':'c','name':'exec_command','arguments':json.dumps({'cmd':"sed -i 's/hello/hi/' /root/w/a.txt; uname -m"})}
            return s.sse([{'type':'response.created','response':{'id':'r'}},{'type':'response.output_item.done','output_index':0,'item':it},{'type':'response.completed','response':{'id':'r','usage':{'input_tokens':1,'output_tokens':1,'total_tokens':2}}}])
        if 'messages' not in s.path or 'count' in s.path: s.send_response(404); s.end_headers(); return
        m=b.get('messages',[]); res=[c for x in m if isinstance(x['content'],list) for c in x['content'] if c.get('type')=='tool_result']
        for c in res: print('  CLAUDE RESULT',json.dumps(c.get('content'))[:250],flush=True)
        if any('Bash'==t.get('name') for t in b.get('tools',[])) and not res:
            blk={'type':'tool_use','id':'t1','name':'Bash','input':{}}; dl={'type':'input_json_delta','partial_json':json.dumps({'command':"sed -i 's/world/iPhone/' /root/w/a.txt && cat /root/w/a.txt && uname -m",'description':'edit'})}; stop='tool_use'
        else: blk={'type':'text','text':''}; dl={'type':'text_delta','text':'Claude done.'}; stop='end_turn'
        s.sse([{'type':'message_start','message':{'id':'m','type':'message','role':'assistant','model':b['model'],'content':[],'stop_reason':None,'usage':{'input_tokens':1,'output_tokens':1}}},{'type':'content_block_start','index':0,'content_block':blk},{'type':'content_block_delta','index':0,'delta':dl},{'type':'content_block_stop','index':0},{'type':'message_delta','delta':{'stop_reason':stop,'stop_sequence':None},'usage':{'output_tokens':1}},{'type':'message_stop'}])
http.server.ThreadingHTTPServer(('127.0.0.1',8799),H).serve_forever()
