import os, sys, io, time, importlib, tempfile
tmp=tempfile.mkdtemp(); os.environ["DB_PATH"]=os.path.join(tmp,"t.db"); os.environ.pop("DATABASE_URL",None)
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import app as A, database, ipfs_service
from blockchain_service import BlockchainError
from ipfs_service import IPFSError

class Fake:  # same interface and rules as SafeDox.sol (positive limit, receiver only, revoke, decrement)
    def __init__(s): s.docs={}; s.n=0
    def share_document_tx(s,sender,receiver,cid,view_limit):
        assert view_limit>0; s.n+=1
        s.docs[s.n]=dict(cid=cid,sender=sender,receiver=receiver,view_limit=view_limit,views_remaining=view_limit,revoked=False)
        return s.n,"0xtx"
    def get_document_info(s,i): return dict(s.docs[i])
    def can_access(s,i,r):
        d=s.docs[i]; return (not d["revoked"]) and d["views_remaining"]>0 and d["receiver"].lower()==r.lower()
    def access_document_tx(s,doc_id,requester):
        if not s.can_access(doc_id,requester): raise BlockchainError("denied")
        s.docs[doc_id]["views_remaining"]-=1; return "0xa",1
    def get_inbox(s,r): return [i for i,d in s.docs.items() if d["receiver"].lower()==r.lower()]
chain=Fake(); A.get_chain=lambda: chain
store={}
def up(b,filename="x"): c=ipfs_service.compute_cid_v0(b); store[c]=b; return c
ipfs_service.upload_ciphertext=up
ipfs_service.fetch_ciphertext=lambda c: store[c]
c=A.app.test_client()
S="0x"+"11"*20; R="0x"+"22"*20; X="0x"+"33"*20
res=[]
def rec(name,ok,note=""): res.append((name,ok)); print(("PASS " if ok else "FAIL ")+name+(" - "+note if note else ""))

# 1 register
r=c.post("/api/auth/register",json=dict(username="alice",password="pw12345678",address=S,public_key="0x04"+"aa"*64,key_backup="BKP"))
rec("Register a new user",r.status_code==200 and database.get_public_key(S) is not None,"key backup stored" )
r=c.post("/api/auth/register",json=dict(username="bob",password="pw12345678",address=R,public_key="0x04"+"bb"*64))
# 2 login on a second device (fresh client, no session)
c2=A.app.test_client(); r=c2.post("/api/auth/login",json=dict(username="alice",password="pw12345678")); j=r.get_json()
rec("Log in on a second device",r.status_code==200 and j["address"]==S and j["public_key"].endswith("aa"*64))
rec("Wrong password refused",c2.post("/api/auth/login",json=dict(username="alice",password="nope")).status_code==401)
def send(name="a.pdf",limit="3",allow=None,exp=None,data=b"ciphertext"+os.urandom(16)):
    f={"ciphertext":(io.BytesIO(data),name),"wrapped_key":"d3JhcA==","sender":S,"receiver":R,"view_limit":limit}
    if allow: f["allow_download"]="true"
    if exp: f["expires_in"]=str(exp)
    return c.post("/api/upload",data=f,content_type="multipart/form-data")
# 3 file type
for bad in ("a.exe","a.txt","a.png","noext"):
    r=send(bad); assert r.status_code==415,(bad,r.status_code)
rec("Upload a file that is not PDF, DOC or DOCX",True,"4 types rejected with 415")
rec("Upload PDF and DOCX accepted",send("a.pdf").status_code==200 and send("b.docx").status_code==200)
# 4 expiry
r=send(); d=r.get_json()["doc_id"]; v0=chain.docs[d]["views_remaining"]
with database.get_connection() as cn:
    cn.execute("UPDATE wrapped_keys SET expires_at=? WHERE doc_id=?",(int(time.time())-5,d)); cn.commit()
r=c.post("/api/access",json=dict(doc_id=d,requester=R))
rec("Open an expired document",r.status_code==403 and chain.docs[d]["views_remaining"]==v0,"refused, views unchanged")
# 5 allow download
r=send(limit="3",allow=True); j=r.get_json(); d2=j["doc_id"]
rec("Send with Allow download: limit forced to 1, expiry 7 days",j["view_limit"]==1 and chain.docs[d2]["view_limit"]==1 and abs(j["expires_at"]-int(time.time())-7*86400)<5)
r=c.post("/api/access",json=dict(doc_id=d2,requester=R)); ok1=r.status_code==200 and r.get_json()["allow_download"] is True and r.get_json()["views_remaining"]==0
r2=c.post("/api/access",json=dict(doc_id=d2,requester=R))
rec("Allow download: the single view returns the file for an offline copy; then locked",ok1 and r2.status_code==403)
# 6 IPFS fetch fails -> no view spent
r=send(); d3=r.get_json()["doc_id"]; orig=ipfs_service.fetch_ciphertext
def boom(c_): raise IPFSError("timeout")
ipfs_service.fetch_ciphertext=boom; r=c.post("/api/access",json=dict(doc_id=d3,requester=R))
rec("Open when IPFS fetch fails",r.status_code==502 and chain.docs[d3]["views_remaining"]==3,"error, no view spent")
ipfs_service.fetch_ciphertext=orig
r=c.post("/api/access",json=dict(doc_id=d3,requester=R)); rec("Retry after the failure succeeds",r.status_code==200 and chain.docs[d3]["views_remaining"]==2)
# 7 inbox delete
r=c.post("/api/inbox/delete",json=dict(doc_id=d3,requester=X)); rec("Delete from inbox as someone else",r.status_code==403)
r=c.post("/api/inbox/delete",json=dict(doc_id=d3,requester=R)); hid=database.hidden_doc_ids(R)
rec("Delete from inbox as the receiver",r.status_code==200 and d3 in hid and d3 in chain.docs and chain.docs[d3]["views_remaining"]==2,"hidden for receiver; chain record unchanged")
rec("Delete from inbox does not hide it for the sender",d3 not in database.hidden_doc_ids(S))
# 8 restart: reload database module on the same file
importlib.reload(database)
rec("Restart the server, then log in",database.verify_login("alice","pw12345678")["address"]==S and database.get_wrapped_key(d3) is not None,"accounts and wrapped keys survive a restart (SQLite file used here)")
print("TOTAL",sum(o for _,o in res),"/",len(res))