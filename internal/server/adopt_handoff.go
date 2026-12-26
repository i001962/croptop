package server

import (
 "context"
 "crypto/aes"
 "crypto/cipher"
 "crypto/ecdh"
 "crypto/hkdf"
 "crypto/rand"
 "crypto/sha256"
 "encoding/base64"
 "encoding/hex"
 "encoding/json"
 "errors"
 "net/http"
 "sync"
 "time"
)

type adoptSession struct {
 ID string
 Private *ecdh.PrivateKey
 Expires time.Time
 Status string
 SiteID string
 Error string
}

var adoptMu sync.Mutex
var adoptSessions = map[string]*adoptSession{}

func b64(b []byte) string { return base64.RawURLEncoding.EncodeToString(b) }
func unb64(s string) ([]byte, error) { return base64.RawURLEncoding.DecodeString(s) }

func (s *Server) routesAdoptHandoff(mux *http.ServeMux) {
 mux.HandleFunc("POST /v0/croptop/adopt/handoff/start", s.adoptStart)
 mux.HandleFunc("GET /v0/croptop/adopt/handoff/{id}", s.adoptStatus)
 mux.HandleFunc("POST /v0/croptop/adopt/handoff/{id}/complete", s.adoptComplete)
 mux.HandleFunc("OPTIONS /v0/croptop/adopt/handoff/{id}/complete", s.adoptComplete)
 mux.HandleFunc("GET /adopt-test", s.adoptTestPage)
 mux.HandleFunc("GET /adopt-sdk", s.adoptSDKPage)
}

func (s *Server) adoptStart(w http.ResponseWriter, r *http.Request) {
 priv, err := ecdh.P256().GenerateKey(rand.Reader)
 if err != nil { writeErr(w, 500, err); return }
 raw := make([]byte, 16); rand.Read(raw)
 id := hex.EncodeToString(raw)
 sess := &adoptSession{ID:id, Private:priv, Expires:time.Now().Add(5*time.Minute), Status:"waiting"}
 adoptMu.Lock(); adoptSessions[id]=sess; adoptMu.Unlock()
 req := map[string]any{"v":1,"id":id,"publicKey":b64(priv.PublicKey().Bytes()),"callback":"http://"+r.Host+"/v0/croptop/adopt/handoff/"+id+"/complete","expires":sess.Expires.Unix()}
 rb,_ := json.Marshal(req)
 writeJSON(w,200,map[string]any{"id":id,"status":"waiting","expires":sess.Expires.Unix(),"hyperpassUrl":"https://hyperpass.castrater.xyz/#adopt="+b64(rb),"testUrl":"/adopt-test#adopt="+b64(rb)})
}

func getAdopt(id string) *adoptSession { adoptMu.Lock(); defer adoptMu.Unlock(); return adoptSessions[id] }

func (s *Server) adoptStatus(w http.ResponseWriter, r *http.Request) {
 sess := getAdopt(r.PathValue("id"))
 if sess == nil { writeErr(w,404,errors.New("handoff expired")); return }
 if time.Now().After(sess.Expires) && sess.Status=="waiting" { sess.Status="expired" }
 writeJSON(w,200,map[string]any{"id":sess.ID,"status":sess.Status,"siteId":sess.SiteID,"error":sess.Error})
}

func corsAdopt(w http.ResponseWriter) {
 w.Header().Set("Access-Control-Allow-Origin","https://hyperpass.castrater.xyz")
 w.Header().Set("Access-Control-Allow-Methods","POST, OPTIONS")
 w.Header().Set("Access-Control-Allow-Headers","Content-Type")
 w.Header().Set("Access-Control-Allow-Private-Network","true")
}

func (s *Server) adoptComplete(w http.ResponseWriter, r *http.Request) {
 corsAdopt(w)
 if r.Method == http.MethodOptions { w.WriteHeader(204); return }
 sess := getAdopt(r.PathValue("id"))
 if sess == nil || time.Now().After(sess.Expires) || sess.Status != "waiting" { writeErr(w,400,errors.New("handoff expired or already used")); return }
 var in struct{ PublicKey string `json:"publicKey"`; Ciphertext string `json:"ciphertext"` }
 if err := json.NewDecoder(r.Body).Decode(&in); err != nil { writeErr(w,400,err); return }
 pubBytes,err := unb64(in.PublicKey); if err != nil { writeErr(w,400,err); return }
 pub,err := ecdh.P256().NewPublicKey(pubBytes); if err != nil { writeErr(w,400,err); return }
 shared,err := sess.Private.ECDH(pub); if err != nil { writeErr(w,400,err); return }
 key,err := hkdf.Key(sha256.New, shared, []byte(sess.ID), "hyperpass-release-app-key-v1", 32); if err != nil { writeErr(w,500,err); return }
 ct,err := unb64(in.Ciphertext); if err != nil { writeErr(w,400,err); return }
 block,err := aes.NewCipher(key); if err != nil { writeErr(w,500,err); return }
 gcm,err := cipher.NewGCM(block); if err != nil { writeErr(w,500,err); return }
 if len(ct) < gcm.NonceSize() { writeErr(w,400,errors.New("ciphertext too short")); return }
 plain,err := gcm.Open(nil, ct[:gcm.NonceSize()], ct[gcm.NonceSize():], []byte(sess.ID)); if err != nil { writeErr(w,400,errors.New("could not decrypt handoff")); return }
 var payload struct{ Name string `json:"name"`; PEM string `json:"pem"` }
 if err := json.Unmarshal(plain,&payload); err != nil || payload.Name=="" || payload.PEM=="" { writeErr(w,400,errors.New("handoff payload missing name or pem")); return }
 sess.Status="adopting"
 go func() {
  ctx,cancel := context.WithTimeout(context.Background(),15*time.Minute); defer cancel()
  s.mu.Lock(); defer s.mu.Unlock()
  id,err := s.Pub.Adopt(ctx,payload.Name,[]byte(payload.PEM),false)
  if err != nil { sess.Status="error"; sess.Error=err.Error(); return }
  s.Pub.Render.Render(ctx,id); sess.SiteID=id; sess.Status="done"
 }()
 writeJSON(w,202,map[string]string{"status":"adopting"})
}

func (s *Server) adoptTestPage(w http.ResponseWriter, r *http.Request) {
 w.Header().Set("Content-Type","text/html; charset=utf-8")
 w.Write([]byte(adoptTestHTML))
}

const adoptTestHTML = `<!doctype html><meta charset=utf-8><title>Hyperpass adopt test</title>
<body style="font-family:system-ui;max-width:640px;margin:40px auto;padding:20px">
<h1>Approve Croptop install</h1><p>Test authenticator. Paste site address and PEM once. It is encrypted to the waiting Croptop install.</p>
<label>Site address<br><input id=name style="width:100%" placeholder="k51..."></label><br><br>
<label>Site key PEM<br><textarea id=pem rows=8 style="width:100%"></textarea></label><br>
<button id=go>Approve and send encrypted</button><pre id=out></pre>
<script>
const b64u=b=>btoa(String.fromCharCode(...new Uint8Array(b))).replaceAll('+','-').replaceAll('/','_').replaceAll('=','');
const ub64=s=>Uint8Array.from(atob(s.replaceAll('-','+').replaceAll('_','/')),c=>c.charCodeAt(0));
go.onclick=async()=>{try{
 const req=JSON.parse(new TextDecoder().decode(ub64(location.hash.split('adopt=')[1])));
 const pair=await crypto.subtle.generateKey({name:'ECDH',namedCurve:'P-256'},true,['deriveBits']);
 const pub=await crypto.subtle.importKey('raw',ub64(req.publicKey),{name:'ECDH',namedCurve:'P-256'},false,[]);
 const shared=await crypto.subtle.deriveBits({name:'ECDH',public:pub},pair.privateKey,256);
 const base=await crypto.subtle.importKey('raw',shared,'HKDF',false,['deriveKey']);
 const key=await crypto.subtle.deriveKey({name:'HKDF',hash:'SHA-256',salt:new TextEncoder().encode(req.id),info:new TextEncoder().encode('hyperpass-release-app-key-v1')},base,{name:'AES-GCM',length:256},false,['encrypt']);
 const nonce=crypto.getRandomValues(new Uint8Array(12));
 const plain=new TextEncoder().encode(JSON.stringify({name:name.value.trim(),pem:pem.value}));
 const ct=new Uint8Array(await crypto.subtle.encrypt({name:'AES-GCM',iv:nonce,additionalData:new TextEncoder().encode(req.id)},key,plain));
 const body={publicKey:b64u(await crypto.subtle.exportKey('raw',pair.publicKey)),ciphertext:b64u(new Uint8Array([...nonce,...ct]))};
 const r=await fetch(req.callback,{method:'POST',headers:{'content-type':'application/json'},body:JSON.stringify(body)});
 out.textContent='Sent: '+r.status+' '+(await r.text());
}catch(e){out.textContent=String(e)}};
</script></body>`

func (s *Server) adoptSDKPage(w http.ResponseWriter, r *http.Request) {
 w.Header().Set("Content-Type","text/html; charset=utf-8")
 w.Write([]byte(adoptSDKHTML))
}
const adoptSDKHTML = `<!doctype html><meta charset=utf-8><meta name=viewport content="width=device-width,initial-scale=1">
<body style="font-family:system-ui;margin:24px;color:#111">
<h2>Add your Hyperpass site</h2>
<p>Connect, choose your site, approve this Croptop install. Everything stays in this sheet.</p>
<button id=go style="font-size:16px;padding:12px 18px;border-radius:999px">Continue with Hyperpass</button>
<p id=out role=status></p>
<div id=seal hidden><p>No sealed Croptop site key yet. Paste it once; Hyperpass seals it, then this sheet adopts it.</p>
<p><input id=name placeholder="Site address k51…" style="width:100%"></p>
<p><textarea id=pem placeholder="Site PEM" rows=6 style="width:100%"></textarea></p>
<button id=sealbtn>Seal in Hyperpass and add site</button></div>
<script src="https://hyperpass.castrater.xyz/hyperpass.js"></script>
<script>
go.onclick=async()=>{go.disabled=true;out.textContent='Connecting…';try{
 const s=await (await fetch('/v0/croptop/adopt/handoff/start',{method:'POST',headers:{'content-type':'application/json'},body:'{}'})).json();
 const req=JSON.parse(new TextDecoder().decode(Uint8Array.from(atob(s.hyperpassUrl.split('#adopt=')[1].replaceAll('-','+').replaceAll('_','/')),c=>c.charCodeAt(0))));
 await Hyperpass.connect({app:'croptop-desktop',appName:'Croptop',placement:'modal'});
 if(!Hyperpass.releaseAppKey) throw new Error('Hyperpass SDK releaseAppKey is not live yet');
 out.textContent='Choose your site and approve…';
 let payload;
 try{payload=await Hyperpass.releaseAppKey({app:'croptop-desktop',item:'site-key',requestId:req.id,publicKey:req.publicKey,expires:req.expires,purpose:'Add your site to Croptop on this Mac'});}
 catch(e){seal.hidden=false;out.textContent='One-time setup needed.';await new Promise((res,rej)=>{sealbtn.onclick=async()=>{try{
   const bytes=new TextEncoder().encode(JSON.stringify({name:name.value.trim(),pem:pem.value.trim()}));
   const b64=btoa(String.fromCharCode(...bytes)).replaceAll('+','-').replaceAll('/','_').replaceAll('=','');
   await Hyperpass.sealAppKey({app:'croptop-desktop',item:'site-key',label:name.value.trim(),payload:b64,requestId:req.id,expires:req.expires,purpose:'Save your Croptop site key in Hyperpass'});
   pem.value='';seal.hidden=true;res();
  }catch(x){rej(x)}}});
  payload=await Hyperpass.releaseAppKey({app:'croptop-desktop',item:'site-key',requestId:req.id,publicKey:req.publicKey,expires:req.expires,purpose:'Add your site to Croptop on this Mac'});}
 out.textContent='Adding your site…';
 const r=await fetch(req.callback,{method:'POST',headers:{'content-type':'application/json'},body:JSON.stringify(payload)});
 if(!r.ok) throw new Error(await r.text());
 for(;;){const st=await (await fetch('/v0/croptop/adopt/handoff/'+s.id)).json();
  if(st.status==='done'){out.textContent='Done. Your site is in Croptop.';window.webkit?.messageHandlers?.adopt?.postMessage(st);return}
  if(st.status==='error'||st.status==='expired') throw new Error(st.error||'Handoff expired');
  await new Promise(r=>setTimeout(r,1200));}
}catch(e){out.textContent=String(e.message||e);go.disabled=false}};
</script></body>`
