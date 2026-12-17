import io
import json
import os
import re
import sys
import traceback
import zipfile

JOB = os.environ.get("JOB_DIR", "/job")
PLUGINS = os.environ.get("PLUGINS_DIR", "/plugins")
MAX_DEPTH = 3

def file_types(source):
    for line in source.splitlines():
        if re.match(r"\s+file_types\s*=", line):
            words = re.findall(r"""['"]([^'"]*)['"]""", line.split("=", 1)[1])
            types = [w.lower().strip(". ") for w in words if w.strip(". ")]
            return [] if "*" in types else types
    return []

def declare(zips):
    result = {}
    for name in zips:
        path = os.path.join(PLUGINS, os.path.basename(name))
        entry = {"accepts": [], "acsm": False}
        try:
            with zipfile.ZipFile(path) as zf:
                names = zf.namelist()
                if "__init__.py" in names:
                    entry["accepts"] = file_types(zf.read("__init__.py").decode("utf-8", "replace"))
                entry["acsm"] = "libadobeAccount.py" in names
        except (OSError, zipfile.BadZipFile):
            pass
        result[name] = entry
    return result

KINDS = {"FileTypePlugin": "File type", "InterfaceActionBase": "Interface",
         "MetadataSourcePlugin": "Metadata source", "MetadataReaderPlugin": "Metadata reader",
         "MetadataWriterPlugin": "Metadata writer", "CatalogPlugin": "Catalog",
         "StoreBase": "Store", "EditBookToolPlugin": "Edit book tool", "ViewerPlugin": "Viewer"}

def plugin_info(read, names):
    try:
        source = read("__init__.py").decode("utf-8", "replace")
    except KeyError:
        return None
    has_marker = any(re.match(r"plugin-import-name-\w+\.txt$", n) for n in names)
    if not has_marker and "calibre.customize" not in source:
        return None
    kind = None
    for bases in re.findall(r"^class\s+\w+\s*\(([^)]*)\)", source, re.M):
        for base in re.split(r"[,\s]+", bases):
            base = base.split(".")[-1]
            if base in KINDS and (kind is None or base == "FileTypePlugin"):
                kind = KINDS[base]
    name = None
    m = re.search(r"^\s+name\s*=\s*(?:'([^']+)'|\"([^\"]+)\"|(\w+))", source, re.M)
    if m:
        name = m.group(1) or m.group(2)
        if m.group(3):
            c = re.search(r"^%s\s*=\s*(?:'([^']+)'|\"([^\"]+)\")" % re.escape(m.group(3)), source, re.M)
            name = c and (c.group(1) or c.group(2))
    return {"name": name, "kind": kind or "unknown", "supported": kind == "File type"}

def scan_zip(zf, label, id_prefix, depth, found, zip_name):
    names = zf.namelist()
    roots = sorted({n[:-len("__init__.py")] for n in names
                    if n.endswith("__init__.py") and (n == "__init__.py" or n[:-len("__init__.py")].endswith("/"))},
                   key=len)
    taken = []
    for root in roots:
        if any(root.startswith(t) for t in taken):
            continue
        inside = [n[len(root):] for n in names if n.startswith(root)]
        info = plugin_info(lambda n, r=root: zf.read(r + n), inside)
        if info:
            taken.append(root)
            info.update(id=id_prefix + root, location=(root + " in " if root else "") + label)
            info["name"] = info["name"] or (root.rstrip("/").split("/")[-1] if root else zip_name)
            found.append(info)
    if depth >= MAX_DEPTH:
        return
    for n in names:
        if n.lower().endswith(".zip") and not any(n.startswith(t) for t in taken):
            try:
                inner = zipfile.ZipFile(io.BytesIO(zf.read(n)))
            except zipfile.BadZipFile:
                continue
            scan_zip(inner, n + " in " + label, id_prefix + n + "!", depth + 1, found,
                     os.path.splitext(os.path.basename(n))[0])

def inspect(archive):
    found = []
    with zipfile.ZipFile(archive) as zf:
        scan_zip(zf, os.path.basename(archive), "", 0, found, os.path.splitext(os.path.basename(archive))[0])
    return found

def extract(archive, plugin_id, out_path):
    *zips, folder = plugin_id.split("!")
    zf = zipfile.ZipFile(archive)
    for inner in zips:
        zf = zipfile.ZipFile(io.BytesIO(zf.read(inner)))
    entries = [i for i in zf.infolist() if i.filename.startswith(folder) and i.filename != folder]
    if not any(i.filename == folder + "__init__.py" for i in entries):
        raise ValueError("No calibre plugin at %s" % plugin_id)
    with zipfile.ZipFile(out_path, "w", zipfile.ZIP_DEFLATED) as out:
        for i in entries:
            name = i.filename[len(folder):]
            if not name or name.endswith("/") or name.startswith("/") or ".." in name.split("/"):
                continue
            if (i.external_attr >> 16) & 0o170000 == 0o120000:
                continue
            out.writestr(name, zf.read(i.filename))

def main():
    spec = json.load(open(os.path.join(JOB, "spec.json")))
    action = spec["action"]
    out = os.path.join(JOB, "out")
    os.makedirs(out, exist_ok=True)
    if action == "declare":
        result = declare(spec["zips"])
    elif action == "inspect":
        result = inspect(os.path.join(JOB, "in", os.path.basename(spec["name"])))
    elif action == "extract":
        extract(os.path.join(JOB, "in", os.path.basename(spec["name"])), spec["id"], os.path.join(out, "plugin.zip"))
        result = None
    else:
        raise ValueError("unknown action %r" % action)
    if result is not None:
        with open(os.path.join(out, "result.json"), "w") as f:
            json.dump(result, f)
    open(os.path.join(JOB, "ok"), "w").close()

try:
    main()
except zipfile.BadZipFile:
    open(os.path.join(JOB, "error.txt"), "w").write("Couldn't read the zip")
    sys.exit(0)
except Exception as e:
    traceback.print_exc()
    open(os.path.join(JOB, "error.txt"), "w").write(str(e) or e.__class__.__name__)
    sys.exit(0)
