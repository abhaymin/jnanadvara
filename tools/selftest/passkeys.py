"""A site that takes passkeys, for passkeys.test: Yubico's python-fido2 is the judge, so nothing of ours checks itself.
   docker run -d --rm --name vw-jn -p 127.0.0.1:8231:80 -e I_REALLY_WANT_VOLATILE_STORAGE=true vaultwarden/server
   python3 passkeys.py http://localhost:8231 [8792]     makes a throwaway account, pk8792@example.local, holding two passkeys
                                                        written as Bitwarden's own apps write them, then serves the site
Never point this at your own server."""
import base64, json, os, sys, uuid, urllib.request
from http.server import BaseHTTPRequestHandler, HTTPServer
sys.argv[1:] = sys.argv[1:] or ["http://localhost:8231"]
from bitwarden import person, lock, ask, AT, PASS
from cryptography.hazmat.primitives import hashes, hmac, padding, serialization as ser
from cryptography.hazmat.primitives.asymmetric import ec
from cryptography.hazmat.primitives.ciphers import Cipher, algorithms, modes
from fido2.server import Fido2Server
from fido2.webauthn import AttestedCredentialData, PublicKeyCredentialRpEntity, PublicKeyCredentialUserEntity, AuthenticatorData
from fido2.cose import ES256

PORT = int((sys.argv + ["8792"])[2])
u64 = lambda b: base64.urlsafe_b64encode(b).decode().rstrip("=")
raw = lambda s: base64.urlsafe_b64decode(s + "=" * (-len(s) % 4))
key, _, token = person(f"pk{PORT}@example.local")
who = json.loads(raw(token.split(".")[1]))["sub"]

def unlock(text):
    iv, ct, mac = (base64.b64decode(p) for p in text[2:].split("|"))
    h = hmac.HMAC(key[32:], hashes.SHA256()); h.update(iv + ct); h.verify(mac)
    d = Cipher(algorithms.AES(key[:32]), modes.CBC(iv)).decryptor(); p = padding.PKCS7(128).unpadder()
    return (p.update(d.update(ct) + d.finalize()) + p.finalize()).decode()

known, counts = {}, {}          # what the site has: credential id -> its public key, and its last count
def login(name, rp=None, counter=0, reprompt=0, password=b"pw"):
    x = lambda s: lock(key, s.encode()); keys = []
    if rp:
        k = ec.generate_private_key(ec.SECP256R1()); cid = str(uuid.uuid4())
        keys = [{"credentialId": x(cid), "keyType": x("public-key"), "keyAlgorithm": x("ECDSA"), "keyCurve": x("P-256"),
                 "keyValue": x(u64(k.private_bytes(ser.Encoding.DER, ser.PrivateFormat.PKCS8, ser.NoEncryption()))), "rpId": x(rp),
                 "userHandle": x(u64(name.encode())), "userName": x(name), "counter": x(str(counter)), "rpName": x("Test site"),
                 "userDisplayName": x(name), "discoverable": x("true"), "creationDate": "2026-01-01T00:00:00.000Z"}]
        known[uuid.UUID(cid).bytes] = AttestedCredentialData.create(b"\0" * 16, uuid.UUID(cid).bytes, ES256.from_cryptography_key(k.public_key()))
        counts[uuid.UUID(cid).bytes] = counter
    ask("/api/ciphers", {"type": 1, "name": x(name), "notes": x("keep me"), "favorite": True, "reprompt": reprompt, "folderId": None, "organizationId": None, "encryptedFor": who,
        "login": {"username": x(name), "password": x(password.decode()), "totp": None, "uris": [{"match": None, "uri": x(f"http://localhost:{PORT}/")}], "fido2Credentials": keys}}, token)
login("ann", "localhost")
login("ben", "localhost", counter=5)
login("cat")                                    # a password and no passkey yet: a new one goes in here
login("fay", "fay.localhost", reprompt=1)       # http://fay.localhost, marked "master password re-prompt"
login("eve", "bank.example")                    # another site's

ORIGIN = f"http://localhost:{PORT}"
server = Fido2Server(PublicKeyCredentialRpEntity(id="localhost", name="Test site"), verify_origin=lambda o: o == ORIGIN)
state = {}
PAGE = """<!doctype html><title>Test site</title><body><h1>Test site</h1><script>
window.early = typeof PublicKeyCredential + ' ' + typeof navigator.credentials;
window.r = '';
window.framed = 'no'; addEventListener('message', e => framed = e.data);
const vault = async path => (await fetch('/vault/' + path)).text();
async function go(what, body, more) {
  window.r = 'waiting';
  try {
    const o = await (await fetch('/' + what + '/begin', { method: 'POST', body: JSON.stringify(body || {}) })).json();
    const make = what === 'create';
    const pk = PublicKeyCredential[make ? 'parseCreationOptionsFromJSON' : 'parseRequestOptionsFromJSON'](o.publicKey);
    const c = await navigator.credentials[what](Object.assign({ publicKey: Object.assign(pk, (more || {}).pk) }, (more || {}).top));
    if (!(c instanceof PublicKeyCredential) || !(c.response instanceof (make ? AuthenticatorAttestationResponse : AuthenticatorAssertionResponse)) || !(c.rawId instanceof ArrayBuffer)) throw Error('wrong kinds');
    window.r = await (await fetch('/' + what + '/finish', { method: 'POST', body: JSON.stringify(c) })).text();
  } catch (e) { window.r = e.name + ': ' + e.message; }
}
</script>"""

# A page of another site in a frame, posting as the page's own script does.
FRAME = """<!doctype html><script>
const send = m => window.webkit.messageHandlers.searchPasskey ? webkit.messageHandlers.searchPasskey.postMessage(JSON.stringify(m))
  : webkit.messageHandlers.ipc.postMessage(JSON.stringify({ h: 'searchPasskey', m: JSON.stringify(m) }));
let how = 'sent';
try { for (const code of [undefined, '', 'guess']) { send({ kind: 'hello', id: 1 }); send({ kind: 'get', id: 1, code, options: { challenge: 'AQID', extensions: {} } }); } } catch (e) { how = String(e); }
parent.postMessage(how, '*');
</script>"""

def vault():
    """Everything the server holds now, opened, for the test to look at: {login name: {...}}."""
    said = json.loads(urllib.request.urlopen(urllib.request.Request(AT + "/api/sync", headers={"Authorization": "Bearer " + token, "User-Agent": "selftest"})).read())
    out = {}
    for c in said["ciphers"]:
        if c["deletedDate"]: continue
        l = c["login"]; o = lambda v: unlock(v) if v else None
        out.setdefault(o(l["username"]) or o(c["name"]), []).append({"password": o(l["password"]), "notes": o(c["notes"]), "favorite": c["favorite"], "uris": [o(u["uri"]) for u in l["uris"] or []],
            "passkeys": [{k: (v if k == "creationDate" else o(v)) for k, v in f.items()} for f in l["fido2Credentials"] or []]})
    return out

class Site(BaseHTTPRequestHandler):
    def log_message(self, *_): pass
    def say(self, text, kind="text/plain"):
        self.send_response(200); self.send_header("Content-Type", kind); self.send_header("Cache-Control", "no-store"); self.end_headers(); self.wfile.write(text.encode())
    def do_GET(self):
        if self.path == "/slow":                # a page long on its way: the tab has its address, and still shows the page before
            import time; time.sleep(6)
        if self.path.startswith("/vault/"):
            name, _, path = self.path[7:].partition("/")
            try:
                v = vault()[name]
                for p in filter(None, path.split("/")): v = len(v) if p == "len" else v[int(p) if p.isdigit() else p]
                return self.say(str(v))
            except (KeyError, IndexError, TypeError) as e: return self.say(f"none ({e!r})")
        if self.path == "/frame": return self.say(FRAME, "text/html")
        self.say(PAGE + (f'<iframe src="http://127.0.0.1:{PORT}/frame"></iframe>' if self.path == "/framed" else ""), "text/html")
    def do_POST(self):
        b = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        try:
            if self.path == "/create/begin":
                user = PublicKeyCredentialUserEntity(id=b["user"].encode(), name=b["user"], display_name=b["user"])
                o, state["s"] = server.register_begin(user, credentials=list(known.values()) if b.get("exclude") else [], resident_key_requirement="required", user_verification=b.get("uv", "preferred"))
            elif self.path == "/get/begin":
                o, state["s"] = server.authenticate_begin([known[raw(i)] for i in b["ids"]] if "ids" in b else None, user_verification=b.get("uv", "preferred"))
            elif self.path == "/create/finish":
                a = server.register_complete(state.pop("s"), b)
                c = a.credential_data; known[c.credential_id] = c; counts[c.credential_id] = a.counter
                k = ser.load_der_public_key(raw(b["response"]["publicKey"]))
                assert ES256.from_cryptography_key(k) == c.public_key and raw(b["response"]["authenticatorData"]) == bytes(a)
                return self.say(f"made uv={int(a.is_user_verified())} count={a.counter}")
            else:
                cid = raw(b["id"])
                server.authenticate_complete(state.pop("s"), list(known.values()), b)
                a = AuthenticatorData(raw(b["response"]["authenticatorData"]))
                assert a.counter > counts[cid] or a.counter == counts[cid] == 0, f"count went from {counts[cid]} to {a.counter}"
                counts[cid] = a.counter
                return self.say(f"in as {raw(b['response']['userHandle']).decode()} uv={int(a.is_user_verified())} count={a.counter}")
            self.say(json.dumps(dict(o)), "application/json")
        except Exception as e:
            self.say(f"refused: {e!r}")
print("serving", flush=True)
from socketserver import ThreadingMixIn
type("Threads", (ThreadingMixIn, HTTPServer), {"daemon_threads": True})(("127.0.0.1", PORT), Site).serve_forever()
