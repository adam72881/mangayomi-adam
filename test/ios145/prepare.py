from pathlib import Path

folder = Path('test/ios145')
bundled = Path('lib/eval/javascript/iphone_145.dart').read_text(encoding='utf-8')
trial = (folder / 'socialmediagirls.js').read_text(encoding='utf-8')


def extract(version):
    start = "version: '" + version + "',\n      code: r" + "'" * 3
    assert bundled.count(start) == 1
    script = bundled.split(start, 1)[1].split("'" * 3, 1)[0]
    assert version in script and 'class DefaultExtension' in script
    return script


scripts = {
    'social145': extract('1.0.4'),
    'strip145': extract('1.3.29'),
    'candidate': trial,
}
with (folder / 'generated.dart').open('w', encoding='utf-8') as output:
    for name, script in scripts.items():
        assert "'" * 3 not in script
        output.write('const ' + name + ' = r' + "'" * 3 + script + "'" * 3 + ';\n')

# Solo nell'ambiente temporaneo del simulatore. La 145 resta la base di
# confronto; nessuna modifica al catalogo o ai file della release.
changes = {
    'pubspec.yaml': (
        'version: 0.9.98+145',
        'version: 0.9.98+146',
    ),
    'lib/app_build.dart': (
        'const int appBuildNumber = 145;',
        'const int appBuildNumber = 146;',
    ),
    'ios/Runner/Info.plist': (
        '<string>Mangayomi</string>',
        '<string>Mangayomi 146 v2</string>',
    ),
}
for relative, (old, new) in changes.items():
    path = Path(relative)
    text = path.read_text(encoding='utf-8')
    assert text.count(old) == 1
    path.write_text(text.replace(old, new), encoding='utf-8')
