"""For passwords-page.test and downloads-page.test: seeds pw@example.local on a throwaway Vaultwarden, then serves
downloads: /file/<name> at once, /slow/<name> over about 8 s; and /vault/<name>, that login as the server has it now.
   docker run -d --rm --name vw-jn -p 127.0.0.1:8231:80 -e I_REALLY_WANT_VOLATILE_STORAGE=true vaultwarden/server
   python3 managers.py http://localhost:8231 [8795]
Never point this at your own server."""
import base64, json, sys, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from bitwarden import person, lock, ask, hashes, padding, Cipher, algorithms, modes, hashlib, hmac

key, _, token = person("pw@example.local")
who = json.loads(base64.urlsafe_b64decode(token.split(".")[1] + "=="))["sub"]
x = lambda s: s and lock(key, s.encode())

def unlock(text):
    if not text: return ""
    iv, ct, mac = (base64.b64decode(p) for p in text[2:].split("|"))
    assert hmac.compare_digest(hmac.new(key[32:], iv + ct, hashlib.sha256).digest(), mac)
    d = Cipher(algorithms.AES(key[:32]), modes.CBC(iv)).decryptor(); p = padding.PKCS7(128).unpadder()
    return (p.update(d.update(ct) + d.finalize()) + p.finalize()).decode()

def vault(name):
    out = []
    for c in ask("/api/ciphers", None, token, method="GET")["data"]:
        c = {k[:1].lower() + k[1:]: v for k, v in c.items()}; l = c["login"]
        if unlock(c["name"]) == name:
            out.append("|".join([unlock(l["username"]), unlock(l["password"]), unlock(l["totp"]), unlock(c["notes"]), unlock(l["uris"][0]["uri"]),
                f"star {c['favorite']}", f"passkeys {len(l.get('fido2Credentials') or [])}", f"binned {bool(c.get('deletedDate'))}"]))
    return "none" if not out else " & ".join(out)

def login(name, user, word, site, totp=None, passkey=False, star=False, notes=None):
    keys = [{"credentialId": x("0b9f4f5e-0000-4000-8000-000000000001"), "keyType": x("public-key"), "keyAlgorithm": x("ECDSA"),
             "keyCurve": x("P-256"), "keyValue": x("AA"), "rpId": x(site), "userHandle": x("AA"), "userName": x(user), "counter": x("0"),
             "rpName": x(name), "userDisplayName": x(user), "discoverable": x("true"), "creationDate": "2026-01-01T00:00:00.000Z"}] if passkey else []
    ask("/api/ciphers", {"type": 1, "name": x(name), "notes": x(notes), "favorite": star, "reprompt": 0, "folderId": None, "organizationId": None,
        "encryptedFor": who, "login": {"username": x(user), "password": x(word), "totp": x(totp),
        "uris": [{"match": None, "uri": x(f"https://{site}/")}], "fido2Credentials": keys}}, token)

login("Forge", "ann", "Long-And-Lovely-41", "forge.example", totp="JBSWY3DPEHPK3PXP", star=True, notes="first line")
login("Mail", "ann@mail.example", "Other-Quite-Fine-77", "mail.example", passkey=True, totp="JBSWY3DPEHPK3PXP")
login("Shop", "ann", "Twice-Used-Word-12", "shop.example")
login("Club", "ann", "Twice-Used-Word-12", "club.example")
login("Old forum", "ann", "abc", "forum.example")

class Site(BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def do_GET(self):
        if self.path == "/" or self.path.startswith("/vault/"):
            body = (vault(self.path[7:].replace("%20", " ")) if self.path != "/" else "<title>Vault</title>").encode()
            self.send_response(200); self.send_header("Content-Type", "text/html" if self.path == "/" else "text/plain")
            self.send_header("Content-Length", str(len(body))); self.end_headers(); self.wfile.write(body); return
        slow = self.path.startswith("/slow/")
        body = b"x" * 200000
        self.send_response(200); self.send_header("Content-Length", str(len(body)))
        self.send_header("Content-Type", "application/octet-stream")
        self.send_header("Content-Disposition", "attachment; filename=" + self.path.split("/")[-1]); self.end_headers()
        for i in range(0, len(body), 10000):
            self.wfile.write(body[i:i + 10000]); self.wfile.flush()
            if slow: time.sleep(0.4)

print("serving", flush=True)
ThreadingHTTPServer(("127.0.0.1", int((sys.argv + ["8795"])[2])), Site).serve_forever()
