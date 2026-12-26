"""The control room: what whoever runs the platform can do to a person, a company and the platform.

``root`` runs the platform, ``look`` may only look. Asha owns a shop, Ravi helps there, Kiran
came in with a key, and Bala owns another shop. Everything goes past the database's own rules,
so who may do it, what is written and what the log says are looked at each time.
"""

import re
from datetime import datetime, timedelta, timezone
from pathlib import Path

import accounts
import auth
import plan_limits
import platform_admin
import platform_checks
import platform_companies
import platform_people
import pytest
import spending
from conftest import saved

NUMBER = "KX7M2QPA"
KEY = f"{NUMBER.lower()}@key.smartshelfkart.com"
SERVER = Path(platform_people.__file__).resolve().parent
APP = SERVER.parent / "lib"
ROLES = [{"id": one, "name": one.title(), "permissions": {"canViewProducts": True}, "isSystem": True} for one in ("owner", "admin", "manager", "staff", "viewer")]


def record(uid, name, email, company="", role="staff", role_id="staff", shops=(), **more):
    listed = [{"companyId": cid, "companyName": cname, "role": r, "roleId": rid} for cid, cname, r, rid in shops]
    here = next((one for one in listed if one["companyId"] == company), {})
    return {"uid": uid, "name": name, "email": email, "phone": "", "role": role, "roleId": role_id, "companyId": company, "companyName": here.get("companyName", ""),
            "createdAt": datetime.now(timezone.utc), "permissions": {}, "companyMemberships": listed, **more}


@pytest.fixture
def room(api, cloud):
    """Two shops with their people, and two who run the platform."""
    docs, put = cloud.docs, api.accounts.put
    put("root", "root@platform.test", "Root"), put("look", "look@platform.test", "Look")
    docs["superAdmins/root"], docs["superAdmins/look"] = {"email": "root@platform.test", "level": "full"}, {"email": "look@platform.test", "level": "look"}
    put("asha", "asha@shop.test", "Asha"), put("ravi", "ravi@shop.test", "Ravi"), put("kiran", KEY, "Kiran"), put("bala", "bala@shop.test", "Bala")
    cloud.open("s1", saved("Tea"), saved("Salt"), company={"companyName": "Asha Stores", "adminUid": "asha", "permanentJoinCode": "ABC234", "counts": {"products": 9}})
    cloud.open("s2", saved("Ring"), company={"companyName": "Bala Jewels", "adminUid": "bala", "permanentJoinCode": "XYZ789"})
    docs["joinCodeIndex/ABC234"], docs["joinCodeIndex/XYZ789"] = {"companyId": "s1", "companyName": "Asha Stores"}, {"companyId": "s2", "companyName": "Bala Jewels"}
    first, second = ("s1", "Asha Stores"), ("s2", "Bala Jewels")
    docs["users/asha"] = record("asha", "Asha", "asha@shop.test", "s1", "admin", "owner", [(*first, "admin", "owner")])
    docs["users/ravi"] = record("ravi", "Ravi", "ravi@shop.test", "s1", "staff", "staff", [(*first, "staff", "staff"), (*second, "manager", "manager")])
    docs["users/kiran"] = record("kiran", "Kiran", KEY, "s1", "staff", "staff", [(*first, "staff", "staff")])
    docs["users/bala"] = record("bala", "Bala", "bala@shop.test", "s2", "admin", "owner", [(*second, "admin", "owner")])
    cloud.put("s1", "members", {"id": "asha", "uid": "asha", "role": "admin", "roleId": "owner", "name": "Asha", "email": "asha@shop.test"},
              {"id": "ravi", "uid": "ravi", "role": "staff", "roleId": "staff", "name": "Ravi", "email": "ravi@shop.test"},
              {"id": "kiran", "uid": "kiran", "role": "staff", "roleId": "staff", "name": "Kiran", "email": KEY})
    cloud.put("s2", "members", {"id": "bala", "uid": "bala", "role": "admin", "roleId": "owner"}, {"id": "ravi", "uid": "ravi", "role": "manager", "roleId": "manager"})
    cloud.put("s1", "keys", {"id": "kiran", "number": NUMBER, "digits": "482913", "nextDigits": "111222", "name": "Kiran"})
    docs[f"keyTags/{NUMBER}"] = {"companyId": "s1", "shop": "Asha Stores", "name": "Kiran"}
    return cloud


@pytest.fixture
def do(api, room):
    def ask(path, who="root", status=200, **body):
        looks = path in ("me", "accounts", "checks", "ai")
        reply = api.client.request("GET" if looks else "POST", f"/api/platform/{path}", headers={"Authorization": f"Bearer {who}"}, **{"params" if looks else "json": body})
        assert reply.status_code == status, reply.text
        return reply.json()

    return ask


LONG_AGO = datetime.now(timezone.utc) - timedelta(days=30)


def log_of(cloud):
    rows = [d for p, d in cloud.docs.items() if p.startswith("platformAuditLogs/")]
    return sorted(rows, key=lambda row: row["timestamp"])


def said_in(cloud, shop="s1"):
    return [row["action"] for row in cloud.rows(shop, "auditLogs").values()]


# ---------------------------------------------------------------------------
# Who may
# ---------------------------------------------------------------------------

CHANGES = {
    "people/new": {"email": "new@shop.test"}, "people/edit": {"uid": "ravi", "name": "Ravi M"}, "people/block": {"uid": "ravi", "blocked": True}, "people/sign-out": {"uid": "ravi"},
    "people/password": {"uid": "ravi"}, "people/delete": {"uid": "ravi"}, "people/put-in": {"uid": "bala", "company_id": "s1", "role_id": "staff"},
    "people/job": {"uid": "ravi", "company_id": "s1", "role_id": "manager"}, "people/take-out": {"uid": "ravi", "company_id": "s1"},
    "companies/new": {"name": "New Shop", "email": "n@shop.test"}, "companies/rename": {"company_id": "s1", "name": "Asha Mart"}, "companies/owner": {"uid": "ravi", "company_id": "s1"},
    "companies/code": {"company_id": "s1"}, "companies/repair": {"company_id": "s1"}, "companies/erase": {"company_id": "s1"},
    "admins/add": {"email": "ravi@shop.test"}, "admins/level": {"uid": "look", "level": "full"}, "admins/remove": {"uid": "look"}, "checks/repair": {"what": "leftovers", "ids": ["x"]},
}


def test_every_change_is_in_the_list_above(api):
    from test_api import doors

    ours = {path.removeprefix("/api/platform/") for method, path in doors(api.app.routes) if path.startswith("/api/platform/") and method == "POST"}
    assert ours == set(CHANGES) | {"claim", "leave"}


@pytest.mark.parametrize("path", CHANGES)
def test_nobody_else_changes_anything(do, room, api, path):
    """Not an owner of a shop, not somebody who may only look, and nobody who was stopped."""
    before = {p: dict(d) for p, d in room.docs.items()}
    for who, code in (("asha", "not_an_admin"), ("look", "look_only"), ("ravi", "not_an_admin")):
        assert do(path, who, 403, **CHANGES[path])["detail"]["error"] == code
    api.accounts.users["root"].disabled = True
    do(path, "root", 403, **CHANGES[path])
    assert room.docs == before and not api.accounts.signed_out


def test_whoever_may_only_look_sees_everything(do):
    assert len(do("accounts", "look")["accounts"]) == 6 and do("checks", "look")["checked"]["companies"] == 2
    assert do("ai", "look")["total"] == 0


@pytest.mark.parametrize("path", ["accounts", "checks", "ai"])
def test_nobody_else_looks(do, path):
    do(path, "asha", 403)


def test_a_database_that_is_away_is_said_and_not_shown(do, room):
    room.broken.add("superAdmins")
    said = do("people/block", status=503, uid="ravi", blocked=True)["detail"]
    assert said["error"] == "unavailable" and "Traceback" not in str(said)


def test_a_fault_of_ours_names_nothing(do, monkeypatch):
    monkeypatch.setattr(platform_people, "block", lambda *_: {}["secret name"])
    said = do("people/block", status=503, uid="ravi", blocked=True)
    assert "secret" not in str(said) and "moment" in said["detail"]["message"]


# ---------------------------------------------------------------------------
# The owner of the platform
# ---------------------------------------------------------------------------


def test_an_owner_gets_in_again_after_everything_was_deleted(do, api, room, monkeypatch):
    """The database is empty, and so is the list of who runs it."""
    monkeypatch.setenv("PLATFORM_OWNERS", " Boss@Platform.test , second@platform.test")
    room.docs.clear()
    api.accounts.put("boss", "boss@platform.test", "Boss", verified=False)
    assert do("me", "boss") == {"admin": False, "level": "", "claim": "verify"}
    assert do("claim", "boss", 403)["detail"]["error"] == "verify_first" and not room.docs
    api.accounts.users["boss"].email_verified = True
    assert do("me", "boss")["claim"] == "ready"
    assert do("claim", "boss") == {"admin": True, "level": "full", "claim": "no"}
    assert room.docs["superAdmins/boss"]["level"] == "full" and [row["action"] for row in log_of(room)] == ["admin.claim"]


@pytest.mark.parametrize("said, owners", [("", []), (" , ;", []), ("a@x.test", ["a@x.test"]), ("A@x.test, b@y.test", ["a@x.test", "b@y.test"]),
                                          ("a@x.test;b@y.test", ["a@x.test", "b@y.test"])])
def test_the_owners_are_read_from_the_settings(monkeypatch, said, owners):
    monkeypatch.setenv("PLATFORM_OWNERS", said)
    assert platform_admin.owners() == owners


def test_nobody_else_becomes_one(do, room, monkeypatch):
    for owners in ("", "boss@platform.test"):
        monkeypatch.setenv("PLATFORM_OWNERS", owners)
        assert do("me", "asha")["claim"] == "no"
        do("claim", "asha", 403)
    assert "superAdmins/asha" not in room.docs


def test_one_more_and_one_less(do, room):
    made = do("admins/add", email="Ravi@shop.test", level="look")
    assert made["uid"] == "ravi" and room.docs["superAdmins/ravi"]["level"] == "look" and room.docs["superAdmins/ravi"]["addedBy"] == "root"
    do("admins/add", email="ravi@shop.test", level="full")
    room.docs["platformDoors/ravi"] = {"companyId": "s1"}
    do("admins/remove", uid="ravi")
    assert "superAdmins/ravi" not in room.docs and "platformDoors/ravi" not in room.docs
    assert [(row["action"], row.get("before"), row.get("after")) for row in log_of(room)] == [
        ("admin.add", None, {"level": "look"}), ("admin.level", {"level": "look"}, {"level": "full"}), ("admin.remove", {"level": "full"}, None)]


@pytest.mark.parametrize("path, body, code", [
    ("admins/remove", {"uid": "root"}, "yourself"), ("admins/add", {"email": "root@platform.test", "level": "look"}, "yourself"),
    ("admins/add", {"email": "nobody@nowhere.test"}, "no_account"), ("admins/add", {"email": "no mail"}, "bad_email"),
])
def test_what_cannot_be_done_to_an_admin(do, room, path, body, code):
    said = do(path, status=404 if code == "no_account" else 400, **body)["detail"]
    assert said["error"] == code and said["message"] and len(log_of(room)) == 0


def test_the_last_one_with_full_rights_stays(do, room, api):
    room.docs["superAdmins/ravi"] = {"level": "full"}
    del room.docs["superAdmins/root"]
    room.docs["superAdmins/asha"] = {"level": "full"}
    do("admins/remove", "asha", uid="ravi")
    # Asha is the last. Somebody whose rights were just taken away cannot ask any more.
    do("admins/remove", "ravi", 403, uid="asha")
    assert "superAdmins/asha" in room.docs


# ---------------------------------------------------------------------------
# One person
# ---------------------------------------------------------------------------


def test_every_account_is_listed_with_when_it_was_used(do, api):
    api.accounts.put("lost", "lost@old.test", days=400, seen=None)
    rows = {row[0]: row for row in do("accounts")["accounts"]}
    assert rows["kiran"][1] == KEY and rows["lost"][6] is None and rows["asha"][7] > rows["asha"][5]
    assert list(rows)[-1] == "lost", "the newest first"


def test_a_name_changes_wherever_it_stands(do, room, api):
    do("people/edit", uid="kiran", name="  Kiran   Rao ")
    assert room.docs["users/kiran"]["name"] == "Kiran Rao" == api.accounts.users["kiran"].display_name
    assert room.rows("s1", "members")["kiran"]["name"] == room.rows("s1", "keys")["kiran"]["name"] == room.docs[f"keyTags/{NUMBER}"]["name"] == "Kiran Rao"
    row = log_of(room)[-1]
    assert (row["before"], row["after"], row["state"]) == ({"name": "Kiran"}, {"name": "Kiran Rao"}, "done")


def test_an_email_changes_for_the_account_too_and_has_to_be_proved_again(do, room, api):
    do("people/edit", uid="ravi", email=" Ravi.New@Shop.test ", phone="98200 11111")
    assert api.accounts.users["ravi"].email == "ravi.new@shop.test" == room.docs["users/ravi"]["email"] and not api.accounts.users["ravi"].email_verified
    assert {room.rows(shop, "members")["ravi"]["email"] for shop in ("s1", "s2")} == {"ravi.new@shop.test"}
    assert do("people/edit", uid="ravi", phone="98200 11111") == {"changed": False}


@pytest.mark.parametrize("body, code", [({"uid": "ravi", "email": "bala@shop.test"}, "email_taken"), ({"uid": "kiran", "email": "k@shop.test"}, "has_key"), ({"uid": "ravi", "email": KEY}, "bad_email"),
                                        ({"uid": "ravi", "email": "x"}, "bad_email"), ({"uid": "ravi", "name": " "}, "no_name")])
def test_an_edit_that_cannot_be(do, room, body, code):
    before = dict(room.docs["users/ravi"])
    assert do("people/edit", status=400, **body)["detail"]["error"] == code and room.docs["users/ravi"] == before


def test_somebody_who_is_blocked_is_out_at_once_and_can_come_back(do, room, api):
    api.ask("ravi", "s1", "tea kitna hai")                       # known here, and still out in the next moment
    do("people/block", uid="ravi", blocked=True, note="Shared the code")
    assert room.docs["users/ravi"]["blocked"] is True and room.docs["users/ravi"]["blockedNote"] == "Shared the code"
    assert api.accounts.users["ravi"].disabled and api.accounts.signed_out == ["ravi"]
    refused = api.post("/api/chat", "ravi", "s1", question="tea kitna hai")
    assert refused.status_code == 403 and refused.json()["detail"]["error"] == "blocked"
    do("people/block", uid="ravi", blocked=False)
    assert not [key for key in room.docs["users/ravi"] if key.startswith("blocked")] and not api.accounts.users["ravi"].disabled
    api.ask("ravi", "s1", "tea kitna hai")
    assert [row["action"] for row in log_of(room)] == ["person.block", "person.unblock"]


def test_somebody_who_was_blocked_by_the_app_is_out_within_a_minute():
    assert auth._BLOCKED_CACHE_TTL_SECONDS <= 60


@pytest.mark.parametrize("path, more", [("people/block", {"blocked": True}), ("people/delete", {})])
def test_nobody_locks_out_themselves_or_who_runs_the_platform(do, room, path, more):
    assert do(path, status=400, uid="root", **more)["detail"]["error"] == "yourself"
    assert do(path, status=400, uid="look", **more)["detail"]["error"] == "is_admin"
    assert not log_of(room)


def test_signed_out_everywhere(do, room, api):
    do("people/sign-out", uid="ravi")
    assert api.accounts.signed_out == ["ravi"] and room.docs["users/ravi"]["signedOutAt"] <= datetime.now(timezone.utc)


def test_a_link_for_a_new_password(do, room):
    said = do("people/password", uid="ravi")
    assert said == {"link": "https://sign-in.test/new-password?for=ravi"}
    assert "sign-in.test" not in str(log_of(room)), "the link is for them and not for the log"


def test_a_password_that_is_read_out(do, room, api):
    password = do("people/password", uid="ravi", how="temporary")["password"]
    assert re.fullmatch(r"[a-hj-km-np-z2-9]{4}(-[a-hj-km-np-z2-9]{4}){2}", password) and api.accounts.passwords["ravi"] == password
    assert api.accounts.signed_out == ["ravi"] and password not in str(room.docs)


def test_a_key_gets_new_digits(do, room, api):
    said = do("people/password", uid="kiran")
    key = room.rows("s1", "keys")["kiran"]
    assert said["number"] == NUMBER and re.fullmatch(r"\d{6}", said["digits"]) and key["digits"] == said["digits"] and "nextDigits" not in key
    assert api.accounts.passwords["kiran"] == f"Key.{said['digits']}.{NUMBER.lower()}", "as the app makes it (PersonKey.passwordOf)"
    assert said_in(room) == ["digits_updated"]


def test_the_password_of_an_admin_is_their_own(do):
    assert do("people/password", status=400, uid="look")["detail"]["error"] == "is_admin"


def test_digits_nobody_would_try_first(monkeypatch):
    wanted = iter("111111" "123456" "987654" "121212" "482913")
    monkeypatch.setattr(accounts.secrets, "choice", lambda _: next(wanted))
    assert accounts.new_digits() == "482913"


def test_a_new_person_in_a_company(do, room, api):
    made = do("people/new", name="Meena", email="Meena@shop.test", phone="98", company_id="s1", role_id="manager")
    kept = room.docs[f"users/{made['uid']}"]
    assert (kept["name"], kept["email"], kept["companyId"], kept["role"], kept["roleId"], kept["companyName"]) == ("Meena", "meena@shop.test", "s1", "manager", "manager", "Asha Stores")
    assert room.rows("s1", "members")[made["uid"]]["roleId"] == "manager" and made["link"].endswith(made["uid"])
    assert [row["action"] for row in log_of(room)] == ["person.create", "person.add"] and said_in(room) == ["person_joined"]


def test_an_account_that_lost_its_record_gets_one_and_not_a_second_account(do, room, api):
    api.accounts.put("lost", "lost@old.test", "Lost One")
    assert do("people/new", name="", email="lost@old.test")["uid"] == "lost"
    assert room.docs["users/lost"]["name"] == "Lost One" and room.docs["users/lost"]["companyMemberships"] == []


@pytest.mark.parametrize("body, status, code", [({"email": "ravi@shop.test"}, 400, "email_taken"), ({"email": "x@y.test", "company_id": "gone"}, 404, "no_company"),
                                                ({"email": "x@y.test", "company_id": "s1", "role_id": "owner"}, 400, "bad_role"), ({"email": "x@y.test", "company_id": "s1", "role_id": "p_ravi"}, 400, "bad_role")])
def test_a_new_person_that_cannot_be(do, api, body, status, code):
    assert do("people/new", status=status, **body)["detail"]["error"] == code
    assert len(api.accounts.users) == 6, "and no account is left behind"


def test_another_job(do, room):
    room.docs["users/ravi"].update(permissions={"canStockIn": True}, permissionsCompanyId="s1")
    room.put("s1", "roles", {"id": "p_ravi", "permissions": {}})
    do("people/job", uid="ravi", company_id="s1", role_id="manager")
    kept = room.docs["users/ravi"]
    assert (kept["role"], kept["roleId"], kept["permissions"]) == ("manager", "manager", {}) and "p_ravi" not in room.rows("s1", "roles")
    assert {one["companyId"]: one["roleId"] for one in kept["companyMemberships"]} == {"s1": "manager", "s2": "manager"}
    assert room.rows("s1", "members")["ravi"]["role"] == "manager" and said_in(room) == ["role_updated"]


def test_a_job_in_a_shop_they_do_not_have_open(do, room):
    room.put("s2", "roles", {"id": "cashier", "name": "Cashier", "permissions": {}})
    room.docs["users/ravi"].update(permissions={"canStockIn": True}, permissionsCompanyId="s1")
    do("people/job", uid="ravi", company_id="s2", role_id="cashier")
    kept = room.docs["users/ravi"]
    assert (kept["companyId"], kept["roleId"], kept["permissions"]) == ("s1", "staff", {"canStockIn": True}), "nothing of the open shop changes"
    assert room.rows("s2", "members")["ravi"] | {"role": "staff", "roleId": "cashier"} == room.rows("s2", "members")["ravi"]


@pytest.mark.parametrize("body, code", [({"uid": "asha", "company_id": "s1", "role_id": "staff"}, "is_owner"), ({"uid": "bala", "company_id": "s1", "role_id": "staff"}, "not_in"),
                                        ({"uid": "ravi", "company_id": "s1", "role_id": "nothing"}, "bad_role")])
def test_a_job_that_cannot_be(do, body, code):
    assert do("people/job", status=400, **body)["detail"]["error"] == code


def test_put_into_a_second_company(do, room):
    room.put("s1", "removedMembers", {"id": "bala", "uid": "bala"})
    do("people/put-in", uid="bala", company_id="s1", role_id="viewer")
    kept = room.docs["users/bala"]
    assert kept["companyId"] == "s2" and [one["companyId"] for one in kept["companyMemberships"]] == ["s2", "s1"]
    assert room.rows("s1", "members")["bala"]["role"] == "viewer" and not room.rows("s1", "removedMembers")
    assert do("people/put-in", status=400, uid="bala", company_id="s1", role_id="viewer")["detail"]["error"] == "in_already"
    assert do("people/put-in", status=400, uid="kiran", company_id="s2", role_id="viewer")["detail"]["error"] == "has_key"


def test_taken_out_of_one_company_and_only_of_that(do, room, api):
    said = do("people/take-out", uid="ravi", company_id="s1")
    kept = room.docs["users/ravi"]
    assert (kept["companyId"], kept["role"], kept["roleId"]) == ("", "staff", "") and [one["companyId"] for one in kept["companyMemberships"]] == ["s2"]
    assert "ravi" not in room.rows("s1", "members") and "ravi" in room.rows("s2", "members") and room.rows("s1", "removedMembers")["ravi"]["removedBy"] == "platform"
    # They know the old code of the shop.
    assert room.docs["companies/s1"]["permanentJoinCode"] == said["code"] != "ABC234" and "joinCodeIndex/ABC234" not in room.docs and room.docs[f"joinCodeIndex/{said['code']}"]["companyId"] == "s1"
    assert "ravi" in api.accounts.users and said["account_gone"] is False


def test_a_key_is_taken_back_with_its_account(do, room, api):
    assert do("people/take-out", uid="kiran", company_id="s1")["account_gone"] is True
    assert "kiran" not in api.accounts.users and not [p for p in room.docs if "kiran" in p or NUMBER in p]


def test_the_owner_is_not_taken_out(do):
    assert do("people/take-out", status=400, uid="asha", company_id="s1")["detail"]["error"] == "is_owner"


def test_somebody_is_deleted_everywhere(do, room, api):
    room.docs["platformNotes/ravi"] = {"text": "calls often"}
    do("people/delete", uid="ravi")
    assert "ravi" not in api.accounts.users and not [p for p in room.docs if p.endswith("/ravi")]
    row = log_of(room)[-1]
    assert (row["action"], row["targetName"], row["state"], row["before"]) == ("person.delete", "Ravi", "done", {"email": "ravi@shop.test"})


def test_an_owner_is_not_deleted_from_under_their_company(do, room, api):
    said = do("people/delete", status=400, uid="asha")["detail"]
    assert said["error"] == "owns_company" and "Asha Stores" in said["message"] and "asha" in api.accounts.users


def test_when_it_broke_off_the_log_says_so(do, room, api, monkeypatch):
    monkeypatch.setattr(accounts.time, "sleep", lambda _: None)
    api.accounts.delete_users = lambda _: 1 / 0
    do("people/delete", status=503, uid="ravi")
    assert log_of(room)[-1]["state"] == "failed"


# ---------------------------------------------------------------------------
# One company
# ---------------------------------------------------------------------------


def test_a_company_is_opened_for_somebody_new(do, room, api):
    made = do("companies/new", name=" Om  Medical ", email="om@shop.test", owner="Om Sharma", phone="98200", plan={"planId": "growth", "trialDays": 14, "afterPlanId": "starter"},
              settings={"hiddenFeatures": ["boms"], "billing": {"enableRoundOff": True}}, roles=ROLES)
    company, owner = room.docs[f"companies/{made['id']}"], room.docs[f"users/{made['uid']}"]
    assert (company["companyName"], company["adminUid"], company["permanentJoinCode"], company["settings"]["hiddenFeatures"]) == ("Om Medical", made["uid"], made["code"], ["boms"])
    plan = company["plan"]
    assert (plan["planId"], plan["afterPlanId"], plan["status"]) == ("growth", "starter", "active") and 13.9 < (plan["trialEndsAt"] - datetime.now(timezone.utc)).total_seconds() / 86400 < 14.1
    assert (owner["name"], owner["companyId"], owner["role"], owner["roleId"]) == ("Om Sharma", made["id"], "admin", "owner") and room.docs[f"joinCodeIndex/{made['code']}"]["companyId"] == made["id"]
    assert set(room.rows(made["id"], "roles")) == {one["id"] for one in ROLES} and "id" not in room.rows(made["id"], "roles")["staff"] and room.rows(made["id"], "members")[made["uid"]]["roleId"] == "owner"
    assert made["link"] and log_of(room)[-1]["state"] == "done"


def test_a_company_for_somebody_who_has_one_already(do, room):
    made = do("companies/new", name="Bala Second", email="bala@shop.test", roles=ROLES)
    kept = room.docs["users/bala"]
    assert (made["account"], made["link"]) == ("known", "") and kept["companyId"] == "s2" and [one["companyName"] for one in kept["companyMemberships"]] == ["Bala Jewels", "Bala Second"]
    assert room.docs[f"companies/{made['id']}"]["plan"]["planId"] == "max"


def test_another_name_stands_everywhere(do, room):
    do("companies/rename", company_id="s1", name="Asha Mart")
    assert room.docs["companies/s1"]["companyName"] == room.docs["joinCodeIndex/ABC234"]["companyName"] == room.docs[f"keyTags/{NUMBER}"]["shop"] == room.docs["users/asha"]["companyName"] == "Asha Mart"
    assert [one["companyName"] for one in room.docs["users/ravi"]["companyMemberships"]] == ["Asha Mart", "Bala Jewels"] and room.docs["joinCodeIndex/XYZ789"]["companyName"] == "Bala Jewels"
    assert log_of(room)[-1]["before"] == {"name": "Asha Stores"}


def test_a_company_gets_another_owner(do, room):
    do("companies/owner", uid="ravi", company_id="s1")
    assert room.docs["companies/s1"]["adminUid"] == "ravi"
    assert (room.docs["users/ravi"]["role"], room.docs["users/ravi"]["roleId"]) == ("admin", "owner") and (room.docs["users/asha"]["role"], room.docs["users/asha"]["roleId"]) == ("admin", "admin")
    assert {uid: one["roleId"] for uid, one in room.rows("s1", "members").items()} == {"asha": "admin", "ravi": "owner", "kiran": "staff"}
    row = log_of(room)[-1]
    assert (row["before"], row["after"]["owner"]) == ({"owner": "Asha"}, "Ravi")


@pytest.mark.parametrize("uid, code", [("kiran", "has_key"), ("bala", "not_in")])
def test_who_cannot_own_it(do, uid, code):
    assert do("companies/owner", status=400, uid=uid, company_id="s1")["detail"]["error"] == code


def test_a_company_whose_owner_is_gone_gets_one(do, room, api):
    del room.docs["users/asha"], room.docs["companies/s1/members/asha"], api.accounts.users["asha"]
    do("companies/owner", uid="ravi", company_id="s1")
    assert room.docs["companies/s1"]["adminUid"] == "ravi" and "users/asha" not in room.docs


def test_the_code_is_changed_or_taken_away(do, room):
    code = do("companies/code", company_id="s1")["code"]
    assert code != "ABC234" and room.docs["companies/s1"]["permanentJoinCode"] == code and "joinCodeIndex/ABC234" not in room.docs
    assert do("companies/code", company_id="s1", off=True) == {"code": ""} and room.docs["companies/s1"]["permanentJoinCode"] == "" and f"joinCodeIndex/{code}" not in room.docs
    fresh = do("companies/code", company_id="s1")["code"]
    assert room.docs["companies/s1"]["permanentJoinCode"] == fresh and room.docs[f"joinCodeIndex/{fresh}"]["companyId"] == "s1"


def test_counters_are_put_right(do, room):
    """Nothing in the app keeps count of people, so there is no counter for them."""
    room.docs["companies/s1"]["counts"] = {"products": 9, "users": 2}
    assert do("companies/repair", company_id="s1") == {"repaired": ["the counters"]} and room.docs["companies/s1"]["counts"] == {"products": 2}
    assert do("companies/repair", company_id="s1") == {"repaired": []} and len(log_of(room)) == 1, "nothing was wrong the second time"


def test_a_counter_is_right_also_when_the_shop_works_meanwhile(do, room):
    room.meanwhile.append(lambda: (room.put("s1", "products", {"id": "new", "name": "New"}), room.collection("companies").document("s1").update({"counts.products": 10})))
    do("companies/repair", company_id="s1")
    assert room.docs["companies/s1"]["counts"]["products"] == 3


def test_what_every_company_needs_is_put_back(do, room):
    del room.docs["companies/s1/members/ravi"], room.docs["companies/s1/members/asha"], room.docs["joinCodeIndex/ABC234"]
    said = do("companies/repair", company_id="s1", roles=ROLES)
    assert said["repaired"] == ["5 jobs", "2 people", "the code", "the counters"]
    assert {uid: one["roleId"] for uid, one in room.rows("s1", "members").items()} == {"asha": "owner", "ravi": "staff", "kiran": "staff"} and room.docs["joinCodeIndex/ABC234"]["companyId"] == "s1"
    assert do("companies/repair", company_id="s1", roles=ROLES) == {"repaired": []}


def test_a_company_has_one_owner(do, room):
    room.docs["companies/s1/members/ravi"].update(role="admin", roleId="owner")
    assert do("companies/repair", company_id="s1", roles=ROLES)["repaired"][1] == "1 people"
    assert room.rows("s1", "members")["ravi"]["roleId"] == room.docs["users/ravi"]["roleId"] == "admin" and room.rows("s1", "members")["asha"]["roleId"] == "owner"


def test_a_role_that_is_there_is_left_as_it_is(do, room):
    room.put("s1", "roles", {"id": "staff", "name": "Helper", "permissions": {"canStockIn": True}})
    do("companies/repair", company_id="s1", roles=ROLES)
    assert room.rows("s1", "roles")["staff"] == {"name": "Helper", "permissions": {"canStockIn": True}}


def erased(do, room, **more):
    room.docs["companies/s1"]["status"] = "deleted"
    return do("companies/erase", company_id="s1", **more)


def test_only_a_deleted_company_is_erased(do, room):
    assert do("companies/erase", status=400, company_id="s1")["detail"]["error"] == "not_deleted" and "companies/s1/products/tea" in room.docs


def test_nothing_of_an_erased_company_is_left(do, room, api):
    """Also what only this server writes, and what lies outside of the company."""
    room.put("s1", "ai_sessions", {"id": "x"}), room.put("s1", "bill_commits", {"id": "y"})
    room.docs["companies/s1/imports/l1"], room.docs["companies/s1/imports/l1/parts/1"], room.docs["companies/s1/imports/gone/parts/1"] = {}, {}, {}
    room.docs["joinCodeIndex/INVITE"] = {"companyId": "s1"}
    room.docs["announcements/a"], room.docs["announcements/b"] = {"companyId": "s1"}, {"everyone": True, "companyId": ""}
    room.docs["platformNotes/s1"], room.docs["platformDoors/root"] = {"text": "x"}, {"companyId": "s1"}
    said = erased(do, room)
    assert said["done"] and said["gone"]["products"] == 2 and said["gone"]["imports"] == 3 and said["gone"]["people"] == 3
    left = [p for p, d in room.docs.items() if "s1" in p.split("/") or (d.get("companyId") == "s1" and not p.startswith("platformAuditLogs"))]
    assert not left and "announcements/b" in room.docs and "joinCodeIndex/XYZ789" in room.docs
    # A key opens nothing any more. The others keep their account, and their other shop.
    assert "kiran" not in api.accounts.users and {"asha", "ravi"} <= set(api.accounts.users)
    assert room.docs["users/asha"]["companyId"] == "" and [one["companyId"] for one in room.docs["users/ravi"]["companyMemberships"]] == ["s2"]
    row = log_of(room)[-1]
    assert (row["action"], row["targetName"]) == ("company.purge", "Asha Stores")


def test_with_the_accounts_of_whoever_is_in_no_other(do, room, api):
    room.docs["companies/s1/members/root"] = {"uid": "root"}
    erased(do, room, accounts=True)
    assert "asha" not in api.accounts.users and "users/asha" not in room.docs
    assert "ravi" in api.accounts.users, "has another shop"
    assert "root" in api.accounts.users, "runs the platform"


def test_a_big_company_is_erased_in_steps(do, room, monkeypatch):
    monkeypatch.setattr(platform_companies, "_AT_ONCE", 2), monkeypatch.setattr(platform_companies, "SECONDS", -1)
    room.put("s1", "transactions", *[{"id": f"t{n}"} for n in range(7)])
    steps = [erased(do, room)]
    while not steps[-1]["done"]:
        assert "companies/s1" in room.docs and room.docs["companies/s1"]["erasing"] and len(steps) < 40
        steps.append(do("companies/erase", company_id="s1"))
    assert len(steps) > 4 and not [p for p in room.docs if p.startswith("companies/s1")]
    assert [row["action"] for row in log_of(room)] == ["company.purge"], "said once, and before anything was gone"


def test_every_collection_this_server_writes_is_known(room):
    """Erasing asks the database what there is, so nothing has to be listed. This is for the app's
    own list, which the console shows: what only the server writes is not in it."""
    source = "".join(path.read_text() for path in SERVER.glob("*.py"))
    theirs = set(re.findall(r'\.collection\("([A-Za-z_]+)"\)', source))
    listed = (APP / "services/super_admin_service.dart").read_text()
    server_only = {"ai_usage", "ai_sessions", "ai_pending", "bill_commits"}
    root = {"companies", "users", "plans", "superAdmins", "platformDoors", "platformConfig", "platformNotes", "platformAuditLogs", "joinCodeIndex", "keyTags", "announcements", "ai_spending", "system", "voice_lines"}
    assert {one for one in theirs - root - server_only if f"'{one}'" not in listed} == set()


# ---------------------------------------------------------------------------
# What does not fit together
# ---------------------------------------------------------------------------


def found(do):
    return {one["id"]: [item["id"] for item in one["items"]] for one in do("checks")["found"] if one["count"]}


def test_nothing_is_wrong_when_nothing_is(do, room):
    for uid in ("root", "look"):
        room.docs[f"users/{uid}"] = record(uid, uid, f"{uid}@platform.test")
    assert found(do) == {}


def test_everything_that_came_apart_is_found_and_put_right(do, room, api):
    for uid in ("root", "look"):
        room.docs[f"users/{uid}"] = record(uid, uid, f"{uid}@platform.test")
    api.accounts.put("lost", "lost@old.test")
    room.docs["users/ghost"] = record("ghost", "Ghost", "ghost@old.test", "s1", shops=[("s1", "Asha Stores", "staff", "staff")], createdAt=LONG_AGO)
    room.docs["users/bala"].update(companyId="gone")
    room.docs["users/ravi"]["companyMemberships"].append({"companyId": "gone too", "companyName": "Long Ago"})
    room.docs["companies/s3"] = {"companyName": "Nobody's", "adminUid": "nobody", "permanentJoinCode": "ABC234"}
    room.docs["joinCodeIndex/OLD222"], room.docs["keyTags/OLDKEY22"] = {"companyId": "gone"}, {"companyId": "gone", "name": "Old"}
    room.docs["companies/s4/products/p"] = {"name": "left behind"}
    assert found(do) == {
        "account_without_record": ["lost"], "record_without_account": ["ghost"], "company_gone": ["ravi", "bala"], "company_without_owner": ["s3"], "same_code": ["s3"],
        "code_to_nowhere": ["OLD222"], "key_to_nowhere": ["OLDKEY22"], "leftovers": ["s4"],
    }
    for what, ids in (("account_without_record", ["lost"]), ("record_without_account", ["ghost"]), ("company_gone", ["bala"]), ("company_gone", ["ravi"]), ("same_code", ["s3"]), ("code_to_nowhere", ["OLD222"]),
                      ("key_to_nowhere", ["OLDKEY22"]), ("leftovers", ["s4"])):
        said = do("checks/repair", what=what, ids=ids)
        assert (said["done"], said["left"]) == (1, []), what
    assert found(do) == {"company_without_owner": ["s3"]}, "who owns it only somebody can say"
    assert room.docs["users/lost"]["companyId"] == "" and room.docs["users/bala"]["companyId"] == "" and room.docs["companies/s3"]["permanentJoinCode"] != "ABC234"
    assert {row["action"] for row in log_of(room)} >= {"fix.account_without_record", "fix.leftovers"}
    fixes = [row for row in log_of(room) if row["action"].startswith("fix.")]
    assert all((row["after"]["asked"], row["after"]["done"], len(row["after"]["names"])) == (1, 1, 1) for row in fixes) and fixes[0]["after"]["names"] == ["lost@old.test"]


def test_old_accounts_are_deleted_but_never_one_that_is_needed(do, room, api, monkeypatch):
    monkeypatch.setenv("PLATFORM_OWNERS", "boss@platform.test")
    api.accounts.put("old1", "one@old.test"), api.accounts.put("old2", "two@old.test"), api.accounts.put("boss", "boss@platform.test")
    api.accounts.put("out", "out@old.test", blocked=True), api.accounts.put("owns", "owns@old.test")
    room.docs["companies/s3"] = {"companyName": "Still Here", "adminUid": "owns"}
    said = do("checks/repair", what="account_without_record.delete", ids=["old1", "old2", "boss", "root", "asha", "never-was", "out", "owns"])
    assert said == {"done": 2, "left": [], "records": 0} and set(api.accounts.users) == {"root", "look", "asha", "ravi", "kiran", "bala", "boss", "out", "owns"}
    assert log_of(room)[-1]["after"] == {"asked": 8, "done": 2, "names": ["one@old.test", "two@old.test"]}


@pytest.mark.parametrize("what, one, path", [("code_to_nowhere", "ABC234", "joinCodeIndex/ABC234"), ("key_to_nowhere", NUMBER, f"keyTags/{NUMBER}"), ("record_without_account", "ravi", "users/ravi")])
def test_what_was_put_right_in_the_meantime_is_left_alone(do, room, what, one, path):
    assert do("checks/repair", what=what, ids=[one]) == {"done": 0, "left": [], "records": 0} and path in room.docs


def test_a_company_that_is_alive_is_no_leftover(do, room):
    """And it does not stand in the way of the others."""
    room.docs["companies/s4/products/p"] = {"name": "left behind"}
    assert do("checks/repair", what="leftovers", ids=["s1", "never-was", "s4"]) == {"done": 1, "left": [], "records": 1}
    assert "companies/s1/products/tea" in room.docs and "companies/s4/products/p" not in room.docs


def test_a_repair_goes_on_where_it_stopped(do, room, monkeypatch):
    for n in range(5):
        room.docs[f"joinCodeIndex/OLD22{n}"] = {"companyId": "gone"}
    room.docs.update({f"companies/s{shop}/products/{n}": {"name": "left behind"} for shop in (4, 5) for n in range(3)})
    monkeypatch.setattr(platform_companies, "SECONDS", -1.0)
    codes = [f"OLD22{n}" for n in range(5)]
    assert do("checks/repair", what="code_to_nowhere", ids=codes) == {"done": 0, "left": codes, "records": 0}
    ticks = iter(range(1000))
    monkeypatch.setattr(platform_checks.time, "monotonic", lambda: next(ticks))
    monkeypatch.setattr(platform_companies, "SECONDS", 3.0)
    left, rounds = ["s4", "s5"], 0
    while left:
        said = do("checks/repair", what="leftovers", ids=left)
        assert said["done"] or said["records"], "every round brings something"
        left, rounds = said["left"], rounds + 1
    assert rounds > 1 and not [path for path in room.docs if path.startswith(("companies/s4", "companies/s5"))]


def test_whoever_signs_up_this_minute_is_not_looked_at_yet(do, room, api):
    api.accounts.put("new1", "new1@shop.test", days=0.001), api.accounts.put("old1", "old1@shop.test")
    room.docs["users/new2"] = record("new2", "New", "new2@shop.test")
    here = found(do)
    assert "new1" not in here["account_without_record"] and "old1" in here["account_without_record"] and "record_without_account" not in here


def test_a_company_opened_during_the_check_is_no_leftover(do, room, monkeypatch):
    listed = platform_companies.leftovers

    def meanwhile(known):
        room.docs["companies/s9"], room.docs["companies/s9/products/p"] = {"companyName": "Just Now"}, {}
        return listed(known)

    monkeypatch.setattr(platform_companies, "leftovers", meanwhile)
    assert "leftovers" not in found(do)


def test_a_code_stays_with_the_shop_the_index_gives_it_to(do, room):
    room.docs["companies/s1"]["permanentJoinCode"] = "XYZ789"
    assert found(do)["same_code"] == ["s1"]
    do("checks/repair", what="same_code", ids=["s1", "s2"])
    mine = room.docs["companies/s1"]["permanentJoinCode"]
    assert mine != "XYZ789" and room.docs["companies/s2"]["permanentJoinCode"] == "XYZ789" and room.docs["joinCodeIndex/XYZ789"]["companyId"] == "s2"
    assert do("checks/repair", what="same_code", ids=["s1", "s2"])["done"] == 0 and room.docs["companies/s1"]["permanentJoinCode"] == mine


def test_a_repair_nobody_knows(do):
    assert do("checks/repair", status=400, what="company_without_owner", ids=["s1"])["detail"]["error"] == "no_repair"
    assert set(platform_checks.REPAIRS) >= {"leftovers"}


# ---------------------------------------------------------------------------
# Who owns the platform, and who runs it with them
# ---------------------------------------------------------------------------


@pytest.fixture
def two(room, api, monkeypatch):
    """Vera runs the platform as well, and it belongs to Root."""
    monkeypatch.setenv("PLATFORM_OWNERS", "root@platform.test")
    api.accounts.put("vera", "vera@platform.test", "Vera")
    room.docs["superAdmins/vera"] = {"email": "vera@platform.test", "level": "full"}
    return room


@pytest.mark.parametrize("path, body", [
    ("admins/level", {"uid": "root", "level": "look"}), ("admins/add", {"email": "root@platform.test", "level": "look"}), ("admins/remove", {"uid": "root"}), ("people/block", {"uid": "root", "blocked": True}),
    ("people/delete", {"uid": "root"}), ("people/edit", {"uid": "root", "email": "other@platform.test"}),
])
def test_an_owner_keeps_the_platform(do, two, api, path, body):
    before = {path: dict(data) for path, data in two.docs.items()}
    assert do(path, "vera", 400, **body)["detail"]["error"] == "is_owner"
    assert two.docs == before and "root" in api.accounts.users and do("accounts")["owners"] == ["root"]


def test_an_owner_who_only_looks_gets_everything_back(do, two):
    two.docs["superAdmins/root"]["level"] = "look"
    assert do("me") == {"admin": True, "level": "look", "claim": "ready"}
    assert do("claim") == {"admin": True, "level": "full", "claim": "no"} == do("me")


def test_an_owner_can_be_named_by_their_account(do, room, api, monkeypatch):
    """Then it is clear who it is, and no mail is needed."""
    monkeypatch.setenv("PLATFORM_OWNERS", "bOsS1;other@platform.test")
    api.accounts.put("bOsS1", "boss@platform.test", verified=False), api.accounts.put("boss1", "x@platform.test")
    assert do("me", "bOsS1")["claim"] == "ready" and do("me", "boss1")["claim"] == "no"
    assert do("claim", "bOsS1")["level"] == "full"


@pytest.mark.parametrize("path, body", [("people/new", {}), ("people/edit", {"uid": "ravi"}), ("companies/new", {"name": "Boss Stores"})])
def test_the_email_of_an_owner_is_given_to_nobody(do, two, api, monkeypatch, path, body):
    monkeypatch.setenv("PLATFORM_OWNERS", "root@platform.test,boss@platform.test")
    assert do(path, "vera", 400, email="Boss@platform.test", **body)["detail"]["error"] == "is_owner"
    assert not [one for one in api.accounts.users.values() if one.email == "boss@platform.test"]


def test_whoever_is_added_has_proved_the_mailbox(do, room, api):
    api.accounts.put("nils", "nils@platform.test", verified=False)
    assert do("admins/add", status=400, email="nils@platform.test")["detail"]["error"] == "verify_first" and "superAdmins/nils" not in room.docs
    api.accounts.users["nils"].email_verified = True
    assert do("admins/add", email="nils@platform.test", level="look")["uid"] == "nils"


def test_a_level_is_changed_for_an_account_and_not_for_an_email(do, two):
    two.docs["superAdmins/look"]["email"] = "vera@platform.test"
    do("admins/level", uid="look", level="full")
    assert two.docs["superAdmins/look"]["level"] == "full" and log_of(two)[-1]["targetId"] == "look"
    assert do("admins/level", status=404, uid="asha", level="look")["detail"]["error"] == "not_there"


def test_two_who_take_each_other_out_at_once(do, two, monkeypatch):
    """The second one has no rights any more when it is their turn."""
    monkeypatch.setenv("PLATFORM_OWNERS", "")
    two.meanwhile.append(two.collection("superAdmins").document("root").delete)
    assert do("admins/remove", status=403, uid="vera")["detail"]["error"] == "not_an_admin"
    assert "superAdmins/vera" in two.docs


def test_another_admins_account_is_theirs(do, two, api):
    del two.docs["superAdmins/look"]["level"]
    for path, body in (("people/edit", {"uid": "look", "email": "x@platform.test"}), ("people/password", {"uid": "look"}), ("people/new", {"email": "look@platform.test"})):
        assert do(path, "vera", 400, **body)["detail"]["error"] == "is_admin"
    assert api.accounts.users["look"].email == "look@platform.test" and not api.accounts.passwords


def test_a_pass_from_before_they_were_signed_out_is_not_taken(do, room, api):
    do("people/sign-out", uid="look")
    assert do("accounts", "look@90", 401)["detail"]["error"] == "signed_out" and do("me", "look@90", 401)
    assert do("accounts", "look")["accounts"]


# ---------------------------------------------------------------------------
# What holds when something goes wrong, or two write at once
# ---------------------------------------------------------------------------


def test_who_is_in_a_shop_says_the_shop(do, room):
    """The list on somebody's own record is theirs to write."""
    room.docs["users/bala"]["companyMemberships"].append({"companyId": "s1", "companyName": "Asha Stores", "role": "admin", "roleId": "admin"})
    for path, body in (("companies/owner", {}), ("people/job", {"role_id": "admin"})):
        assert do(path, status=400, uid="bala", company_id="s1", **body)["detail"]["error"] == "not_in"
    assert room.docs["companies/s1"]["adminUid"] == "asha" and "bala" not in room.rows("s1", "members")
    # It can be taken off that list, and the shop notices nothing.
    assert do("people/take-out", uid="bala", company_id="s1") == {"code": "", "account_gone": False}
    assert [one["companyId"] for one in room.docs["users/bala"]["companyMemberships"]] == ["s2"] and room.docs["companies/s1"]["permanentJoinCode"] == "ABC234" and not said_in(room)


def test_a_company_that_is_gone_is_taken_off_the_list(do, room):
    room.docs["users/bala"]["companyMemberships"].append({"companyId": "gone", "companyName": "Long Ago"})
    do("people/take-out", uid="bala", company_id="gone")
    assert [one["companyId"] for one in room.docs["users/bala"]["companyMemberships"]] == ["s2"]


def test_a_key_goes_only_with_its_own_shop(do, room, api):
    room.put("s2", "members", {"id": "kiran", "uid": "kiran", "role": "staff", "roleId": "staff"})
    assert do("people/take-out", uid="kiran", company_id="s2")["account_gone"] is False
    assert "kiran" in api.accounts.users and room.docs["users/kiran"]["companyId"] == "s1" and "kiran" not in room.rows("s2", "members") and f"keyTags/{NUMBER}" in room.docs


def test_two_changes_to_one_person_are_both_there(do, room):
    room.docs["users/new"] = record("new", "New", "new@shop.test")
    other = {"companyId": "s9", "companyName": "Another", "role": "staff", "roleId": "staff"}
    room.meanwhile.append(lambda: room.collection("users").document("new").update({"companyMemberships": [other], "blocked": True}))
    do("people/put-in", uid="new", company_id="s1", role_id="staff")
    kept = room.docs["users/new"]
    assert [one["companyId"] for one in kept["companyMemberships"]] == ["s9", "s1"] and kept["blocked"] is True


def test_two_handovers_at_once_leave_one_owner(do, room):
    room.put("s1", "members", {"id": "bala", "uid": "bala", "role": "staff", "roleId": "staff"})
    room.meanwhile.append(lambda: platform_people.make_owner(platform_admin.Admin("look"), "bala", "s1"))
    do("companies/owner", uid="ravi", company_id="s1")
    assert room.docs["companies/s1"]["adminUid"] == "ravi"
    assert {uid: one["roleId"] for uid, one in room.rows("s1", "members").items()} == {"asha": "admin", "bala": "admin", "ravi": "owner", "kiran": "staff"}


@pytest.fixture
def plans_count(room):
    """The platform is not free for everyone any more."""
    room.docs["publicConfig/platform"] = {"freeForAll": False}


def test_a_full_company_and_a_deleted_one_take_nobody(do, room, plans_count):
    room.docs["companies/s1"]["plan"] = {"planId": "starter"}
    said = do("people/put-in", status=400, uid="bala", company_id="s1", role_id="staff")["detail"]
    assert said["error"] == "plan_full" and "Starter has room for 3" in said["message"]
    assert do("people/new", status=400, email="fourth@shop.test", company_id="s1")["detail"]["error"] == "plan_full", "before an account is made"
    assert not [path for path in room.docs if path.startswith("users/made")]
    room.docs["companies/s1"].update(plan={"planId": "starter", "limitOverrides": {"users": -1}}, status="deleted")
    assert do("people/put-in", status=400, uid="bala", company_id="s1", role_id="staff")["detail"]["error"] == "deleted"
    room.docs["companies/s1"]["status"] = "active"
    do("people/put-in", uid="bala", company_id="s1", role_id="staff")


def test_somebody_without_a_record_is_kept_out_too(do, room, api):
    api.accounts.put("lost", "lost@old.test")
    do("people/block", uid="lost", blocked=True, note="No more.")
    kept = room.docs["users/lost"]
    assert (kept["blocked"], kept["blockedNote"], kept["uid"], kept["companyId"]) == (True, "No more.", "lost", "")
    do("people/block", uid="lost", blocked=False)
    assert "blocked" not in room.docs["users/lost"] and not api.accounts.users["lost"].disabled


def test_an_email_that_changed_only_halfway_is_finished(do, room, api):
    room.goes_wrong[1] = "before"
    do("people/edit", status=503, uid="ravi", email="r@new.test")
    assert api.accounts.users["ravi"].email == "r@new.test" and room.docs["users/ravi"]["email"] == "ravi@shop.test"
    assert do("people/edit", uid="ravi", email="r@new.test")["changed"] is True
    assert room.docs["users/ravi"]["email"] == room.rows("s1", "members")["ravi"]["email"] == room.rows("s2", "members")["ravi"]["email"] == "r@new.test"
    assert do("people/edit", uid="ravi", email="r@new.test") == {"changed": False}


def test_a_name_that_changed_only_halfway_is_finished(do, room, monkeypatch):
    monkeypatch.setattr(platform_companies, "_PEOPLE_AT_ONCE", 1)
    room.goes_wrong[2] = "before"
    do("companies/rename", status=503, company_id="s1", name="Asha Mart")
    assert room.docs["companies/s1"]["companyName"] == "Asha Stores"
    do("companies/rename", company_id="s1", name="Asha Mart")
    assert {room.docs[f"users/{uid}"]["companyMemberships"][0]["companyName"] for uid in ("asha", "ravi", "kiran")} == {"Asha Mart"} and room.docs["companies/s1"]["companyName"] == "Asha Mart"


def test_an_account_that_was_not_deleted_is_never_called_deleted(do, room, api, monkeypatch):
    monkeypatch.setattr(accounts.time, "sleep", lambda _: None)
    api.accounts.keeps.add("ravi")
    assert "Try again" in do("people/delete", status=503, uid="ravi")["detail"]["message"]
    assert "users/ravi" in room.docs and log_of(room)[-1]["state"] == "failed"
    api.accounts.keeps.clear()
    do("people/delete", uid="ravi")
    assert "users/ravi" not in room.docs and said_in(room) == said_in(room, "s2") == ["person_removed"]


def test_an_open_app_hears_of_a_new_password(do, room):
    do("people/password", uid="ravi", how="temporary"), do("people/password", uid="kiran")
    assert room.docs["users/ravi"]["signedOutAt"] and room.docs["users/kiran"]["signedOutAt"]


def test_what_somebody_wrote_on_their_record_stops_nothing(do, room):
    room.docs["users/ravi"]["companyMemberships"] += [{"companyId": "a/b"}, {"companyId": ""}, {"companyId": 7}, "x"]
    room.docs["companies/s1"]["permanentJoinCode"] = "a/b"
    do("people/edit", uid="ravi", name="Ravi M")
    do("people/take-out", uid="ravi", company_id="s1")
    assert re.fullmatch("[A-Z2-9]{6}", room.docs["companies/s1"]["permanentJoinCode"])
    room.docs["users/ravi"]["companyMemberships"] = 7
    room.docs["companies/s1"].update(permanentJoinCode="a/b", counts="many")
    room.put("s1", "members", {"id": "x" * 200, "uid": 5})
    assert do("companies/repair", company_id="s1")["repaired"] == ["the code", "the counters"]
    do("people/edit", uid="ravi", name="Ravi")
    assert erased(do, room)["done"]


def test_a_new_code_leaves_the_code_of_another_shop_alone(do, room):
    room.docs["companies/s1"]["permanentJoinCode"] = "XYZ789"
    for off in (False, True):
        room.docs["companies/s1"]["permanentJoinCode"] = "XYZ789"
        do("companies/code", company_id="s1", off=off)
        assert room.docs["joinCodeIndex/XYZ789"]["companyId"] == "s2"


# ---------------------------------------------------------------------------
# A first way in
# ---------------------------------------------------------------------------


def test_an_account_nobody_proved_gets_another_password_first(do, room, api):
    """Anybody can sign up with any email. Whoever opens the link has the mailbox."""
    api.accounts.put("early", "wanted@shop.test", verified=False)
    made = do("companies/new", name="Wanted Stores", email="wanted@shop.test", id="A" * 20)
    assert (made["account"], made["uid"]) == ("new_password", "early") and made["link"] and api.accounts.passwords["early"] and "early" in api.accounts.signed_out
    # Its answer was lost, and it is sent again.
    assert do("companies/new", name="Wanted Stores", email="wanted@shop.test", id="A" * 20) == made
    api.accounts.passwords.clear()
    api.accounts.put("ravi", "ravi@shop.test", "Ravi", verified=False)
    assert do("companies/new", name="Ravi Two", email="ravi@shop.test")["account"] == "known" and not api.accounts.passwords, "at work in a shop: it stays as it is"


def test_a_company_that_is_asked_for_twice_is_opened_once(do, room, api):
    room.goes_wrong[1] = "before"
    body = {"name": "New Shop", "email": "n@shop.test", "id": "B" * 20}
    do("companies/new", status=503, **body)
    made = do("companies/new", **body)
    assert (made["id"], made["account"]) == ("B" * 20, "new") and made["link"]
    assert do("companies/new", **body) == made and len([1 for path in room.docs if re.fullmatch("companies/[^/]+", path)]) == 3
    assert do("companies/new", status=400, name="Other", email="bala@shop.test", id="B" * 20)["detail"]["error"] == "id_taken"


def test_without_a_link_everything_else_is_done(do, room, api, monkeypatch):
    monkeypatch.setattr(api.accounts, "generate_password_reset_link", lambda _: 1 / 0)
    made = do("companies/new", name="New Shop", email="n@shop.test")
    assert (made["account"], made["link"]) == ("new", "") and f"companies/{made['id']}" in room.docs
    person = do("people/new", email="p@shop.test")
    assert person["link"] == "" and log_of(room)[-1]["targetId"] == person["uid"], "the line is on their own page"


# ---------------------------------------------------------------------------
# Whose account goes with a company
# ---------------------------------------------------------------------------


@pytest.mark.parametrize("with_accounts", [False, True])
def test_a_company_takes_only_its_own_people_along(do, room, api, with_accounts):
    """What lies in a shop its owner wrote. Whose account goes says the sign-in and their own record."""
    for uid in ("bala", "root"):
        room.put("s1", "keys", {"id": uid, "number": "ABCD2345", "digits": "482913"}), room.put("s1", "members", {"id": uid, "uid": uid})
    api.accounts.put("alone", "alone@shop.test")
    room.docs["users/alone"] = record("alone", "Alone", "alone@shop.test")
    room.put("s1", "members", {"id": "alone", "uid": "alone"})
    api.accounts.users["asha"].disabled = True
    erased(do, room, accounts=with_accounts)
    assert set(api.accounts.users) == {"root", "look", "asha", "ravi", "bala", "alone"}, "Kiran's key opened only this shop, and whoever is blocked stays so"
    assert room.docs["users/bala"]["companyId"] == "s2" and "companies/s2/products/ring" in room.docs


def test_the_line_of_an_erased_company_says_who_went(do, room, monkeypatch):
    monkeypatch.setattr(platform_companies, "SECONDS", -1.0)
    rounds = [erased(do, room, accounts=True)]
    assert (log_of(room)[-1]["state"], rounds[0]["done"]) == ("begun", False)
    while not rounds[-1]["done"]:
        rounds.append(do("companies/erase", company_id="s1"))
    line = room.docs["platformAuditLogs/purge-s1"]
    assert (line["state"], line["after"]) == ("done", {"accounts": "deleted too", "people": 3, "deleted": ["Asha", "Kiran"]}), "what was chosen first holds to the end"
    assert sum(one["gone"].get("people", 0) for one in rounds) == 3, "each is counted once"
    assert do("companies/erase", company_id="s1") == {"done": True, "gone": {}}, "the last answer was lost"
    assert do("companies/erase", status=404, company_id="never-was")["detail"]["error"] == "no_company"


def test_an_owner_takes_their_shop_along(do, room, api):
    """All of it, also what no app may delete. Only they, only alone in it, and with their password."""
    room.put("s1", "auditLogs", {"id": "l1"}), room.put("s1", "khata", {"id": "k1"})
    assert do("leave", "ravi", 403, company_id="s1")["detail"]["error"] == "not_yours" == do("leave", "bala", 403, company_id="s1")["detail"]["error"]
    assert do("leave", "root", 403, company_id="s1")["detail"]["error"] == "not_yours", "super admins have a door of their own for that"
    assert do("leave", "asha", 400, company_id="s1")["detail"]["error"] == "not_empty" and "companies/s1/khata/k1" in room.docs
    do("people/take-out", uid="ravi", company_id="s1"), do("people/take-out", uid="kiran", company_id="s1")
    api.accounts.users["asha"].tokens_valid_after_timestamp = 0
    assert do("leave", "asha@1000", 401, company_id="s1")["detail"]["error"] == "sign_in_again"
    assert do("leave", "asha", company_id="s1")["done"] and not [path for path in room.docs if path.startswith("companies/s1")]
    assert "asha" in api.accounts.users and room.docs["users/asha"]["companyId"] == "", "their account they delete themselves"
    assert room.docs["platformAuditLogs/purge-s1"]["actorUid"] == "asha" and do("leave", "asha", company_id="s1") == {"done": True, "gone": {}}


def test_records_with_very_much_in_them_go_in_halves(do, room, monkeypatch):
    from google.api_core.exceptions import InvalidArgument

    whole = room.batch

    def small():
        batch = whole()
        commit = batch.commit

        def not_too_big(**_):
            if len(batch.waiting) > 1 and any("/products/" in ref.path for ref, _ in batch.waiting):
                raise InvalidArgument("Transaction too big. Decrease transaction size.")
            commit()

        batch.commit = not_too_big
        return batch

    monkeypatch.setattr(room, "batch", small)
    assert erased(do, room)["done"] and not [path for path in room.docs if path.startswith("companies/s1")]


def test_what_is_too_long_is_said_in_words(do, room):
    said = do("people/block", status=422, uid="ravi", blocked=True, note="x" * 700)["detail"]
    assert said["error"] == "bad_request" and "too long" in said["message"]
    assert do("people/new", status=422, email="a@shop.test", company_id="s1/members/ravi")["detail"]["error"] == "bad_request"


# ---------------------------------------------------------------------------
# Working inside a company
# ---------------------------------------------------------------------------


def door(room, uid="root", shop="s1", hours=2.0):
    auth.forget(uid, shop)
    room.docs[f"platformDoors/{uid}"] = {"companyId": shop, "until": datetime.now(timezone.utc) + timedelta(hours=hours)}


def test_nova_works_for_whoever_works_inside(api, room):
    refused = api.post("/api/chat", "root", "s1", question="tea kitna hai")
    assert refused.status_code == 403
    door(room)
    assert "20" in api.ask("root", "s1", "tea kitna hai")["answer"]
    assert api.post("/api/chat", "root", "s2", question="ring kitna hai").status_code == 403, "the door leads into one shop"


@pytest.mark.parametrize("uid, hours", [("look", 2), ("root", -0.1), ("asha", 2)])
def test_who_has_no_door(api, room, uid, hours):
    door(room, uid, "s2", hours)
    assert api.post("/api/chat", uid, "s2", question="ring kitna hai").status_code == 403


# ---------------------------------------------------------------------------
# Plans
# ---------------------------------------------------------------------------

YESTERDAY, TOMORROW = (datetime.now(timezone.utc) + timedelta(days=n) for n in (-1, 1))


@pytest.mark.parametrize("plan, counts", [
    ({}, "max"), ({"planId": "growth"}, "growth"), ({"planId": "pro", "trialEndsAt": YESTERDAY}, "pro"), ({"planId": "pro", "trialEndsAt": YESTERDAY, "afterPlanId": "starter"}, "starter"),
    ({"planId": "pro", "trialEndsAt": TOMORROW, "afterPlanId": "starter"}, "pro"), ({"planId": "pro", "status": "cancelled", "afterPlanId": "starter"}, "starter"),
    ({"planId": "pro", "status": "cancelled"}, "pro"), ({"planId": "pro", "status": "pastDue", "afterPlanId": "starter"}, "pro"), ({"planId": 5, "trialEndsAt": "x", "afterPlanId": 3}, "max"),
])
def test_which_plan_counts(plan, counts):
    assert plan_limits._plan_id({"plan": plan}) == counts


@pytest.mark.parametrize("says, free", [
    (None, True), ({}, True), ({"signups": {"open": True}}, True), ({"freeForAll": True}, True), ({"freeForAll": None}, True), ({"freeForAll": False}, False),
])
def test_free_for_everyone_puts_every_plan_away(room, paid, says, free):
    """As the app and the rules read it, also before anybody has said anything."""
    if says is not None:
        room.docs["publicConfig/platform"] = says
    company = {"plan": {"planId": "starter"}}
    room.docs["companies/s1"]["plan"] = company["plan"]
    assert plan_limits.free_for_all(room) is free
    assert plan_limits.effective_limit(room, company, "products")[0] == (None if free else 250)
    assert plan_limits.allows(room, company, "aiAssistant") is free and (paid("reader") == "") is free


@pytest.mark.parametrize("own, for_all, free, has", [
    ({}, {}, True, True), ({}, {"billPhotos": False}, True, False), ({"billPhotos": True}, {"billPhotos": False}, True, True), ({"billPhotos": False}, {}, True, False),
    ({"billPhotos": False}, {"billPhotos": True}, True, False), ({}, {"billPhotos": None}, True, True), ({}, {"boms": False}, True, True),
    # Once the plans count, the plan is asked last.
    ({}, {}, False, False), ({"billPhotos": True}, {}, False, True), ({"billPhotos": True}, {"billPhotos": False}, False, True),
])
def test_switched_off_for_all_or_for_one(room, paid, own, for_all, free, has):
    """One shop's own word first, then what holds for all, then the plan. As in the app."""
    room.docs["publicConfig/platform"] = {"features": for_all, "freeForAll": free}
    company = {"plan": {"planId": "starter", "featureOverrides": own}}
    room.docs["companies/s1"]["plan"] = company["plan"]
    assert plan_limits.allows(room, company, "billPhotos") is has and (paid("bill") == "") is has


def test_what_was_said_for_one_company_holds_while_everything_is_free(room, paid):
    plan = room.docs["companies/s1"]["plan"] = {"planId": "max", "limitOverrides": {"products": 7}, "featureOverrides": {"aiAssistant": False}}
    assert plan_limits.effective_limit(room, {"plan": plan}, "products")[0] == 7
    assert (paid("reader"), paid("bill")) == ("off", "")


@pytest.mark.parametrize("own, cap", [({}, 250), ({"products": 0}, 0), ({"products": 7}, 7), ({"products": -1}, None)])
def test_nought_is_none_and_below_is_no_limit(cloud, plans_count, own, cap):
    assert plan_limits.effective_limit(cloud, {"plan": {"planId": "starter", "limitOverrides": own}}, "products")[0] == cap


def test_the_plans_that_come_with_the_server_are_the_apps(cloud):
    """The app has the same list, for when none was published."""
    source = (APP / "models/company_plan_model.dart").read_text()
    for plan_id, ours in plan_limits.SEED_PLANS.items():
        name = "maxTier" if plan_id == "max" else plan_id
        block = source[source.index(f"static const PlanDefinition {name} ="):]
        block = block[:block.index("\n  );")]
        limits = dict(re.findall(r"PlanLimitKeys\.(\w+): (\d+)", block))
        locked = set(re.findall(r"'(\w+)'[,}]", block[block.index("lockedFeatures"):])) if "lockedFeatures" in block else set()
        assert {key: int(value) for key, value in limits.items()} == ours["limits"], plan_id
        assert locked & {"aiAssistant", "billPhotos", "shopScan"} == set(ours.get("locked") or []), plan_id


# ---------------------------------------------------------------------------
# What the AI may cost
# ---------------------------------------------------------------------------


@pytest.fixture
def paid(monkeypatch, room):
    monkeypatch.setattr(spending, "DEVICE_RUPEES", 100.0), monkeypatch.setattr(spending, "PERSON_RUPEES", 300.0)
    # Nobody asks Google here: it is worked out what may be asked.
    room.docs["companies/s1"]["plan"] = {"planId": "max"}

    def why(purpose="reader", uid="ravi", company="s1", used=0.0, on="company"):
        spending.forget()
        spending.pay_by(uid, "a-phone-of-ours", company)
        payer = spending._payer.get()
        for path in [p for p in room.docs if p.startswith("ai_spending/")]:
            del room.docs[path]
        room.docs[f"ai_spending/{getattr(payer, on)}"] = {"rupees": used}
        return spending.stopped(purpose)

    return why


def test_a_company_has_no_limit_of_its_own_until_one_is_set(paid, room):
    assert paid(used=5000) == ""
    room.docs["platformConfig/ai"] = {"companyRupees": 400}
    assert paid(used=399) == "" and paid(used=400) == "used_up"
    room.docs["companies/s1"]["plan"]["aiRupees"] = 900
    assert paid(used=899) == "" and paid(used=900) == "used_up", "what was agreed with this one counts"
    room.docs["companies/s1"]["plan"]["aiRupees"] = -1
    assert paid(used=99999) == ""


@pytest.mark.parametrize("said, used, on, why", [
    ({}, 99, "device", ""), ({}, 100, "device", "used_up"), ({"deviceRupees": 20}, 20, "device", "used_up"), ({"deviceRupees": 500}, 499, "device", ""), ({"deviceRupees": -1}, 9999, "device", ""),
    ({}, 300, "person", "used_up"), ({"personRupees": 1000}, 300, "person", ""), ({"personRupees": 0}, 0, "person", "off"), ({"deviceRupees": "many"}, 100, "device", "used_up"), ({"on": False}, 0, "device", "off"),
])
def test_the_limits_of_the_control_room(paid, room, said, used, on, why):
    room.docs["platformConfig/ai"] = said
    assert paid(used=used, on=on) == why


def test_a_plan_without_nova_costs_nothing_and_is_set_up_all_the_same(paid, room, plans_count):
    room.docs["companies/s1"]["plan"]["planId"] = "starter"
    assert {one: paid(one) for one in ("reader", "help", "bill", "bill_again", "bill_names", "shop_scan", "setup")} == {
        "reader": "off", "help": "off", "bill": "off", "bill_again": "off", "bill_names": "off", "shop_scan": "", "setup": ""}


def test_one_company_can_have_more_or_less_than_its_plan(paid, room, plans_count):
    room.docs["companies/s1"]["plan"] = {"planId": "starter", "featureOverrides": {"aiAssistant": True, "shopScan": False}}
    assert (paid("reader"), paid("bill"), paid("shop_scan")) == ("", "off", "off")
    room.docs["plans/starter"] = {"label": "Starter", "limits": {}, "lockedFeatures": []}
    assert paid("bill") == "", "what is published counts, and not what came with the server"


@pytest.mark.parametrize("status", ["suspended", "deleted"])
def test_a_stopped_company_has_no_ai(paid, room, status):
    room.docs["companies/s1"]["status"] = status
    assert paid() == "off" and paid(uid="bala", company="s2") == ""


def test_the_control_room_counts_also_where_the_server_itself_has_no_limit(paid, room, monkeypatch):
    monkeypatch.setattr(spending, "DEVICE_RUPEES", 0.0), monkeypatch.setattr(spending.practice, "HOSTED", True)
    assert paid(used=5000, on="device") == ""
    room.docs["platformConfig/ai"] = {"deviceRupees": 20}
    assert paid(used=20, on="device") == "used_up"


def test_whoever_runs_the_platform_has_no_limit_but_the_switch_counts(paid, room):
    assert paid(uid="root", used=9999, on="device") == ""
    room.docs["platformConfig/ai"] = {"on": False}
    assert paid(uid="root") == "off"


def test_rules_that_cannot_be_read_stop_nobody(paid, room, monkeypatch):
    room.broken.add("platformConfig")
    assert paid(used=5) == ""


def test_the_shop_hears_that_it_was_switched_off(api, room, monkeypatch):
    import model

    room.docs["platformConfig/ai"] = {"on": False}
    asked = []
    model.stand_in(lambda *_: asked.append(1) or "{}")
    reply = api.ask("asha", "s1", "yaar kuch samajh nahi aa raha dukaan ka")
    assert not asked and ("switched off" in reply["answer"] or "band hai" in reply["answer"])
    assert "20" in api.ask("asha", "s1", "tea kitna hai")["answer"], "what needs no model still works"


def test_what_a_month_cost_and_whom(do, room, monkeypatch):
    monkeypatch.setattr(spending, "DEVICE_RUPEES", 100.0)
    for uid, shop, tokens in (("asha", "s1", 3306), ("ravi", "s1", 6612), ("bala", "s2", 3306)):
        spending.pay_by(uid, f"phone-of-{uid}", shop)
        spending.count("gemini-3.5-flash-lite", {"candidatesTokenCount": tokens})
    room.docs[f"system/nova_voice_{spending._month()}"] = {"chars": 1234}
    said = do("ai")
    assert said["total"] == pytest.approx(4, abs=0.02) and said["calls"] == 3 and said["devices"] == 3 and said["voice"]["chars"] == 1234
    assert [(one["id"], round(one["rupees"])) for one in said["companies"]] == [("s1", 3), ("s2", 1)]
    assert [(one["id"], round(one["rupees"])) for one in said["people"]] == [("ravi", 2), ("asha", 1), ("bala", 1)]
    kept = str({p: d for p, d in room.docs.items() if p.startswith("ai_spending/")})
    assert "s1" not in kept and "ravi" not in kept, "no company and no person is named in the sums"
    assert do("ai", month="202401")["total"] == 0 and do("ai", month="x")["month"] == spending._month()
