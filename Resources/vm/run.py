import contextlib
import filecmp
import io
import json
import os
import re
import shutil
import sys
import tempfile
import traceback
import zipfile

JOB = os.environ.get("JOB_DIR", "/job")
PLUGINS = "/plugins"
ADEPT = "{http://ns.adobe.com/adept}"

ADOBE_ERRORS = {
    "E_LIC_ALREADY_FULFILLED_BY_ANOTHER_USER":
        "this ACSM was already used by another Adobe account or activation. Download a new "
        "ACSM from the shop or library.",
    "E_LIC_ALREADY_RETURNED": "this loan was already returned. Borrow the book again.",
    "E_STREAM_ERROR": "the download link has expired. Download a new ACSM from the shop or library.",
    "E_ADEPT_REQUEST_EXPIRED": "the ACSM has expired. Download a new one from the shop or library.",
    "E_AUTH_FAILED": "the shop or library refused this activation.",
}

class Tee(io.TextIOBase):

    def __init__(self, stream):
        self.stream, self.lines = stream, []

    def write(self, text):
        if isinstance(text, (bytes, bytearray)):
            text = bytes(text).decode("utf-8", "replace")
        self.stream.write(text)
        self.lines = (self.lines + text.splitlines())[-40:]
        return len(text)

    def flush(self):
        self.stream.flush()

class Failure(Exception):
    pass

def find_plugin(zip_name):
    from calibre.customize.ui import initialized_plugins
    zip_path = os.path.join(PLUGINS, zip_name)
    for plugin in initialized_plugins():
        path = getattr(plugin, "plugin_path", None)
        if path and os.path.isfile(path) and filecmp.cmp(path, zip_path, shallow=False):
            return plugin
    raise Failure("calibre didn't load %s (it may not be a File type plugin)" % zip_name)

def only_enable(plugin):
    import calibre.customize.ui as ui
    target = plugin.name
    ui.is_disabled = lambda p: getattr(p, "name", p) != target

def ensure_anonymous_activation(plugin):
    import importlib
    import inspect
    from lxml import etree
    root = ".".join(type(plugin).__module__.split(".")[:2])

    def load(name):
        try:
            return importlib.import_module(root + "." + name)
        except ImportError:
            return importlib.import_module(name)

    libadobe, account, prefs = load("libadobe"), load("libadobeAccount"), load("prefs")
    createDeviceKeyFile, update_account_path = libadobe.createDeviceKeyFile, libadobe.update_account_path
    VAR_VER_BUILD_IDS, VAR_VER_DEFAULT_BUILD_ID = libadobe.VAR_VER_BUILD_IDS, libadobe.VAR_VER_DEFAULT_BUILD_ID
    createDeviceFile, createUser = account.createDeviceFile, account.createUser
    signIn, activateDevice = account.signIn, account.activateDevice

    prefs_class = next(getattr(prefs, n) for n in dir(prefs) if n.endswith("_Prefs"))
    folder = prefs_class()["path_to_account_data"]
    update_account_path(folder)
    try:
        activation = etree.parse(libadobe.get_activation_xml_path())
        credentials = activation.find(ADEPT + "credentials")
        if activation.find(ADEPT + "activationToken") is not None and credentials is not None \
                and credentials.find(ADEPT + "pkcs12") is not None:
            return
    except (OSError, etree.XMLSyntaxError):
        pass

    print("[vm] activating this Mac with Adobe, anonymously")
    idx = VAR_VER_BUILD_IDS.index(VAR_VER_DEFAULT_BUILD_ID)
    existing = [f for f in ("activation.xml", "device.xml", "devicesalt")
                if os.path.exists(os.path.join(folder, f))]
    if existing:
        import time
        backup = os.path.join(folder, "replaced-" + time.strftime("%Y-%m-%d-%H%M%S"))
        os.makedirs(backup)
        for f in existing:
            shutil.move(os.path.join(folder, f), os.path.join(backup, f))
    createDeviceKeyFile()
    createDeviceFile(False, idx)
    user_args = (idx,) + (None,) * (len(inspect.signature(createUser).parameters) - 1)
    steps = [("Couldn't register this Mac with Adobe", createUser, user_args),
             ("Adobe sign-in failed", signIn, ("anonymous", "", "")),
             ("Adobe didn't activate this Mac", activateDevice, (idx, None))]
    for message, fn, args in steps:
        ok, reply = fn(*args)
        if ok is False:
            raise Failure("%s: %s" % (message, str(reply).strip()[:300]))

def run_job():
    spec = json.load(open(os.path.join(JOB, "spec.json")))
    name = spec["name"]
    src = os.path.join(JOB, "in", name)
    ext = os.path.splitext(name)[1].lstrip(".").lower()
    out_dir = os.path.join(JOB, "out")
    os.makedirs(out_dir, exist_ok=True)

    plugin = find_plugin(spec["zip"])
    only_enable(plugin)
    from calibre.customize import FileTypePlugin
    handled = {t.lower().lstrip(".") for t in (getattr(plugin, "file_types", None) or ())}
    if not isinstance(plugin, FileTypePlugin) or ext not in handled:
        shutil.copy2(src, os.path.join(out_dir, name))
        return

    with zipfile.ZipFile(spec_zip_path(spec)) as zf:
        is_acsm_plugin = "libadobeAccount.py" in zf.namelist()
    if ext == "acsm" and is_acsm_plugin:
        ensure_anonymous_activation(plugin)

    work = tempfile.mkdtemp(prefix="plugin-", dir=os.environ.get("CALIBRE_TEMP_DIR"))
    copy = os.path.join(work, name)
    shutil.copy2(src, copy)
    log = Tee(sys.stdout)
    with contextlib.redirect_stdout(log):
        result = plugin.run(copy) or copy

    if ext == "acsm" and os.path.splitext(result)[1].lower() == ".acsm":
        text = " ".join(log.lines)
        if any("auth is missing" in line for line in log.lines):
            raise Failure("The Adobe activation isn't usable. Delete the plugin's account folder "
                          "in calibre-config/plugins to activate again.")
        code = re.search(r'data="(E_[A-Z_]+)', text)
        if code:
            raise Failure("Couldn't get the book: " + ADOBE_ERRORS.get(code.group(1), "Adobe said " + code.group(1)))
        detail = [l.strip() for l in log.lines if l.strip() and "Trying to parse" not in l]
        raise Failure("Couldn't get the book from Adobe: " + " ".join(detail[-3:]))

    out_ext = os.path.splitext(result)[1] or os.path.splitext(name)[1]
    shutil.copy2(result, os.path.join(out_dir, os.path.splitext(name)[0] + out_ext))

def spec_zip_path(spec):
    return os.path.join(PLUGINS, spec["zip"])

def main():
    try:
        run_job()
    except Failure as e:
        message = str(e)
    except SystemExit as e:
        message = "The plugin stopped: %s" % (e.code,)
    except BaseException:
        message = "\n".join(traceback.format_exc().strip().splitlines()[-12:])
    else:
        open(os.path.join(JOB, "ok"), "w").close()
        return
    with open(os.path.join(JOB, "error.txt"), "w") as f:
        f.write(message)

main()
