"""Uploads assets/audio to Roblox (only files not already uploaded) and writes the AudioIds module.
Env: ROBLOX_API_KEY (asset:read, asset:write, asset-permissions:write), UNIVERSE_ID, DRY_RUN, CREATOR_USER_ID / CREATOR_GROUP_ID (optional)."""
import hashlib, json, os, pathlib, sys, time, urllib.error, urllib.request, uuid

ROOT = pathlib.Path("assets/audio")
IDS = ROOT / "ids.json"
MODULE = pathlib.Path("EditedScripts/ReplicatedStorage/AudioIds.lua")
KEY = os.environ.get("ROBLOX_API_KEY", "")
TYPES = {".mp3": "audio/mpeg", ".wav": "audio/wav", ".ogg": "audio/ogg"}


def call(url, data=None, headers=None):
    req = urllib.request.Request(url, data=data, headers={"x-api-key": KEY, **(headers or {})})
    with urllib.request.urlopen(req, timeout=60) as res:
        return json.load(res)


def creator():
    """The experience's owner, so the experience is allowed to play the sounds."""
    for kind, var in (("groupId", "CREATOR_GROUP_ID"), ("userId", "CREATOR_USER_ID")):
        value = os.environ.get(var, "").strip()
        if value:
            if not value.isdigit() or int(value) == 0:
                sys.exit(f"::error::ROBLOX_{var} must be a numeric id, got {value!r}")
            return {kind: value}
    universe = os.environ["UNIVERSE_ID"]
    try:  # Open Cloud also sees private experiences: {"user": "users/1"} or {"group": "groups/1"}
        info = call(f"https://apis.roblox.com/cloud/v2/universes/{universe}")
        for kind in ("group", "user"):
            value = str(info.get(kind, "")).rsplit("/", 1)[-1]
            if value.isdigit() and int(value):
                return {kind + "Id": value}
        print(f"::warning::Universe lookup had no owner: {sorted(info)}")
    except Exception as e:
        print(f"::warning::Universe lookup failed: {e}")
    try:
        with urllib.request.urlopen(f"https://games.roblox.com/v1/games?universeIds={universe}", timeout=60) as res:
            owner = json.load(res)["data"][0]["creator"]
        if owner.get("id") and owner.get("type") in ("User", "Group"):
            return {"groupId" if owner["type"] == "Group" else "userId": str(owner["id"])}
        print(f"::warning::Public lookup gave no usable owner: {owner}")
    except Exception as e:
        print(f"::warning::Public lookup failed: {e}")
    sys.exit("::error::Could not find the experience owner. Add the repo variable ROBLOX_CREATOR_USER_ID "
             "(or ROBLOX_CREATOR_GROUP_ID for a group game) under Settings > Secrets and variables > Actions > Variables.")


def upload(path, name, owner):
    boundary = uuid.uuid4().hex
    meta = {"assetType": "Audio", "displayName": f"StormCounty {name}"[:50],
            "description": "Tornado Simulator: Storm County (MIT)", "creationContext": {"creator": owner}}
    body = (f'--{boundary}\r\nContent-Disposition: form-data; name="request"\r\n\r\n{json.dumps(meta)}\r\n'
            f'--{boundary}\r\nContent-Disposition: form-data; name="fileContent"; filename="{path.name}"\r\n'
            f'Content-Type: {TYPES[path.suffix]}\r\n\r\n').encode() + path.read_bytes() + f"\r\n--{boundary}--\r\n".encode()
    op = call("https://apis.roblox.com/assets/v1/assets", body, {"Content-Type": f"multipart/form-data; boundary={boundary}"})
    for _ in range(60):
        if op.get("done"):
            break
        time.sleep(3)
        op = call("https://apis.roblox.com/assets/v1/" + op["path"])
    if not op.get("done") or "response" not in op:
        raise RuntimeError(f"no asset id: {op.get('error') or op}")
    return int(op["response"]["assetId"])


def grant(assets, universe):
    """Lets the experience play the audio, whoever owns it. Safe to repeat; Roblox cannot revoke it."""
    for i in range(0, len(assets), 50):
        body = {"subjectType": "Universe", "subjectId": universe, "action": "Use",
                "requests": [{"assetId": a, "grantToDependencies": True} for a in assets[i:i + 50]]}
        try:
            req = urllib.request.Request("https://apis.roblox.com/asset-permissions-api/v1/assets/permissions",
                                         data=json.dumps(body).encode(), method="PATCH",
                                         headers={"x-api-key": KEY, "Content-Type": "application/json"})
            with urllib.request.urlopen(req, timeout=60) as res:
                reply = json.load(res)
        except urllib.error.HTTPError as e:
            print(f"::error::Granting audio permission failed: HTTP {e.code} {e.read().decode(errors='replace')}. "
                  "The API key needs asset-permissions:write.")
            sys.exit(1)
        print(f"granted universe {universe} use of {len(reply.get('successAssetIds', []))}/{len(assets[i:i + 50])} audio assets")
        for error in reply.get("errors", []):
            print(f"::warning::Not granted: {error}")


def main():
    ids = json.loads(IDS.read_text()) if IDS.exists() else {}
    files = sorted(p for p in ROOT.glob("*/*") if p.suffix in TYPES)
    digest = {p: hashlib.sha256(p.read_bytes()).hexdigest() for p in files}
    known = {v["hash"]: v["id"] for v in ids.values()}
    owner, missing, stopped = None, [], False
    for path in files:
        name = f"{path.parent.name}/{path.stem}"
        h = digest[path]
        if h not in known and not stopped and os.environ.get("DRY_RUN") != "true":
            try:
                if not owner:
                    owner = creator()
                    print(f"uploading as {owner}", flush=True)
                known[h] = upload(path, name, owner)
                print(f"uploaded {name} -> {known[h]}", flush=True)
                time.sleep(1)
            except urllib.error.HTTPError as e:
                detail = e.read().decode(errors="replace")
                print(f"::warning::{name}: HTTP {e.code} {detail}")
                if "CreatorType" in detail:  # every file would fail the same way
                    sys.exit(f"::error::Roblox rejected the owner {owner}. Set ROBLOX_CREATOR_USER_ID or ROBLOX_CREATOR_GROUP_ID.")
                if e.code in (401, 403):
                    sys.exit("::error::The API key needs asset:read and asset:write for the experience's owner")
                stopped = e.code == 429 or "quota" in detail.lower()
            except Exception as e:  # one bad file must not lose the others
                print(f"::warning::{name}: {e}")
        if h in known:
            ids[name] = {"hash": h, "id": known[h]}
            IDS.write_text(json.dumps(ids, indent=1, sort_keys=True) + "\n")
        else:
            missing.append(name)
    MODULE.parent.mkdir(parents=True, exist_ok=True)
    rows = "".join(f'\t["{n}"] = {ids[n]["id"]},\n' for n in sorted(ids))
    MODULE.write_text("-- Generated by tools/upload_audio.py; do not edit.\nreturn {\n" + rows + "}\n")
    print(f"{len(files) - len(missing)}/{len(files)} audio files have ids")
    if ids and os.environ.get("DRY_RUN") != "true":
        grant([v["id"] for v in ids.values()], os.environ["UNIVERSE_ID"])
    if missing:
        print(f"::warning::Not uploaded yet ({len(missing)}): {', '.join(missing)}. Run the workflow again (check your monthly audio quota).")


main()
