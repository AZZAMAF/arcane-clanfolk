"""Builds ArcaneClanfolk.rbxlx, a place file you can open straight in Roblox Studio
(no Rojo needed). Same layout as default.project.json:
  ReplicatedStorage.Shared <- src/shared, ServerScriptService.Server <- src/server,
  StarterPlayer.StarterPlayerScripts.Client <- src/client
Run: python3 tools/build_place.py [output path]
"""
import os
import sys
from xml.sax.saxutils import escape

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
_ref = [0]


def ref():
    _ref[0] += 1
    return "RBX%08X" % _ref[0]


def name_prop(name):
    return '<string name="Name">%s</string>' % escape(name)


def script_item(path, fname):
    if fname.endswith(".server.luau"):
        cls, name = "Script", fname[: -len(".server.luau")]
    elif fname.endswith(".client.luau"):
        cls, name = "LocalScript", fname[: -len(".client.luau")]
    else:
        cls, name = "ModuleScript", fname[: -len(".luau")]
    with open(path, encoding="utf-8") as f:
        src = f.read()
    assert "]]>" not in src, path
    return '<Item class="%s" referent="%s"><Properties>%s<ProtectedString name="Source"><![CDATA[%s]]></ProtectedString></Properties></Item>' % (
        cls, ref(), name_prop(name), src)


def folder_item(name, path):
    children = []
    for entry in sorted(os.listdir(path)):
        full = os.path.join(path, entry)
        if os.path.isdir(full):
            children.append(folder_item(entry, full))
        elif entry.endswith(".luau"):
            children.append(script_item(full, entry))
    return '<Item class="Folder" referent="%s"><Properties>%s</Properties>%s</Item>' % (ref(), name_prop(name), "".join(children))


def service(cls, children=""):
    return '<Item class="%s" referent="%s"><Properties>%s</Properties>%s</Item>' % (cls, ref(), name_prop(cls), children)


def baseplate():
    # somewhere for the (hidden) avatar to stand while the 2D map is shown on screen
    return (
        '<Item class="Part" referent="%s"><Properties>%s'
        '<bool name="Anchored">true</bool><bool name="Locked">true</bool>'
        '<CoordinateFrame name="CFrame"><X>0</X><Y>-10</Y><Z>0</Z><R00>1</R00><R01>0</R01><R02>0</R02>'
        '<R10>0</R10><R11>1</R11><R12>0</R12><R20>0</R20><R21>0</R21><R22>1</R22></CoordinateFrame>'
        '<Vector3 name="size"><X>512</X><Y>20</Y><Z>512</Z></Vector3>'
        '</Properties></Item>' % (ref(), name_prop("Baseplate"))
    )


def main():
    out = sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, "ArcaneClanfolk.rbxlx")
    parts = [
        '<roblox xmlns:xmime="http://www.w3.org/2005/05/xmlmime" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" version="4">',
        service("Workspace", baseplate()),
        service("ReplicatedStorage", folder_item("Shared", os.path.join(ROOT, "src", "shared"))),
        service("ServerScriptService", folder_item("Server", os.path.join(ROOT, "src", "server"))),
        service("StarterPlayer", service("StarterPlayerScripts", folder_item("Client", os.path.join(ROOT, "src", "client")))),
        "</roblox>",
    ]
    with open(out, "w", encoding="utf-8") as f:
        f.write("\n".join(parts))
    print("wrote", out)


if __name__ == "__main__":
    main()
