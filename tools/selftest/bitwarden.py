"""Seeds a throwaway Vaultwarden for bitwarden.test: al (more logins for the test page than fit under a field) and bo (two-factor on).
   docker run -d --rm --name vw-jn -p 127.0.0.1:8231:80 -e I_REALLY_WANT_VOLATILE_STORAGE=true vaultwarden/server
   python3 bitwarden.py http://localhost:8231 [http://127.0.0.1:8791/login.html]     prints bo's two-factor key
Never point this at your own server."""
import base64, hashlib, hmac, json, os, struct, sys, time, urllib.parse, urllib.request
from cryptography.hazmat.primitives import hashes, padding, serialization
from cryptography.hazmat.primitives.asymmetric import rsa
from cryptography.hazmat.primitives.ciphers import Cipher, algorithms, modes
from cryptography.hazmat.primitives.kdf.hkdf import HKDFExpand

AT, PAGE = sys.argv[1], (sys.argv + ["http://127.0.0.1:8791/login.html"])[2]
assert urllib.parse.urlparse(AT).hostname in ("localhost", "127.0.0.1")
PASS = "Correct-Horse-7"
b64 = lambda b: base64.b64encode(b).decode()

def ask(path, body, token=None, form=False, method="POST"):
    data = urllib.parse.urlencode(body).encode() if form else json.dumps(body).encode()
    head = {"Content-Type": "application/x-www-form-urlencoded" if form else "application/json", "User-Agent": "selftest"}
    if token: head["Authorization"] = "Bearer " + token
    try:
        said = urllib.request.urlopen(urllib.request.Request(AT + path, data, head, method=method)).read().decode()
    except urllib.error.HTTPError as e:
        sys.exit(f"{path}: {e.code} {e.read().decode()[:300]}")
    return said if said[:1] not in ('{', '[', '"') else json.loads(said)

def lock(key, text):
    pad = padding.PKCS7(128).padder(); iv = os.urandom(16)
    enc = Cipher(algorithms.AES(key[:32]), modes.CBC(iv)).encryptor()
    ct = enc.update(pad.update(text) + pad.finalize()) + enc.finalize()
    return f"2.{b64(iv)}|{b64(ct)}|{b64(hmac.new(key[32:], iv + ct, hashlib.sha256).digest())}"

def person(email):
    master = hashlib.pbkdf2_hmac("sha256", PASS.encode(), email.encode(), 600000)
    proof = b64(hashlib.pbkdf2_hmac("sha256", master, PASS.encode(), 1))
    wide = b"".join(HKDFExpand(hashes.SHA256(), 32, w).derive(master) for w in (b"enc", b"mac"))
    key = os.urandom(64); own = rsa.generate_private_key(65537, 2048)
    der = own.private_bytes(serialization.Encoding.DER, serialization.PrivateFormat.PKCS8, serialization.NoEncryption())
    pub = own.public_key().public_bytes(serialization.Encoding.DER, serialization.PublicFormat.SubjectPublicKeyInfo)
    mail = ask("/identity/accounts/register/send-verification-email", {"email": email, "name": "Test", "receiveMarketingEmails": False})
    ask("/identity/accounts/register/finish", {"email": email, "name": "Test", "masterPasswordHash": proof, "masterPasswordHint": "",
        "emailVerificationToken": mail, "userSymmetricKey": lock(wide, key), "kdf": 0, "kdfIterations": 600000,
        "userAsymmetricKeys": {"publicKey": b64(pub), "encryptedPrivateKey": lock(key, der)}})
    token = ask("/identity/connect/token", {"grant_type": "password", "username": email, "password": proof, "scope": "api offline_access",
        "client_id": "desktop", "deviceType": "8", "deviceIdentifier": "11111111-1111-4111-8111-111111111111", "deviceName": "seed"}, form=True)["access_token"]
    return key, proof, token

def code(secret, at):
    h = hmac.new(base64.b32decode(secret), struct.pack(">Q", int(at) // 30), hashlib.sha1).digest(); o = h[-1] & 15
    return f"{(struct.unpack('>I', h[o:o + 4])[0] & 0x7fffffff) % 10**6:06}"

if __name__ == "__main__":
    key, _, token = person("al@example.local")
    who = json.loads(base64.urlsafe_b64decode(token.split(".")[1] + "=="))["sub"]
    for name in [f"user{n}@example.local" for n in range(1, 15)] + ["user3@example.local", "carol"]:
        ask("/api/ciphers", {"type": 1, "name": lock(key, b"Test page"), "notes": None, "favorite": False, "reprompt": 0, "folderId": None, "organizationId": None, "encryptedFor": who,
            "login": {"username": lock(key, name.encode()), "password": lock(key, b"pw-" + name.encode()), "totp": None, "uris": [{"match": None, "uri": lock(key, PAGE.encode())}]}}, token)
    _, proof, token = person("bo@example.local")
    said = ask("/api/two-factor/get-authenticator", {"masterPasswordHash": proof}, token)
    got = said.get("authenticator", said)
    ask("/api/two-factor/authenticator", {"key": got["key"], "token": code(got["key"], time.time() - 30), "masterPasswordHash": proof,
        "userVerificationToken": said.get("userVerificationToken", "")}, token)
    print(got["key"])
