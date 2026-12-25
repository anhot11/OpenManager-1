import os, random, sqlite3, struct, sys, zipfile, zlib, wave
d, apk = sys.argv[1], sys.argv[2]
os.makedirs(d, exist_ok=True); random.seed(7)
j = lambda n: os.path.join(d, n)
open(j("big.bin"), "wb").write(b"\x7fELF" + os.urandom(20 << 20))
with open(j("big.txt"), "w") as f:
    for i in range(150000): f.write('    val item%d = listOf(%d, %d, "value_%d") // line %d\n' % (i, i, i*3, i, i))
open(j("small.kt"), "w").write("fun main() {\n    println(1)\n}\n" * 50)
open(j("page.html"), "w").write("<html><body><h1>Hi</h1><p>text</p></body></html>")
z = zipfile.ZipFile(apk)
open(j("classes.dex"), "wb").write(z.read("classes.dex"))
open(j("resources.arsc"), "wb").write(z.read("resources.arsc"))
db = sqlite3.connect(j("data.db")); db.execute("create table t(a,b)"); db.executemany("insert into t values(?,?)", [(i, "x%d" % i) for i in range(500)]); db.commit(); db.close()
raw = b"".join(b"\0" + bytes((x + y) % 256 for x in range(1200*3)) for y in range(1200))
c = lambda t, b: struct.pack(">I", len(b)) + t + b + struct.pack(">I", zlib.crc32(t+b) & 0xffffffff)
open(j("pic.png"), "wb").write(b"\x89PNG\r\n\x1a\n" + c(b"IHDR", struct.pack(">IIBBBBB", 1200, 1200, 8, 2, 0, 0, 0)) + c(b"IDAT", zlib.compress(raw)) + c(b"IEND", b""))
w = wave.open(j("song.wav"), "wb"); w.setnchannels(1); w.setsampwidth(2); w.setframerate(8000); w.writeframes(b"\0\0" * 8000 * 20); w.close()
objs = [b"<</Type/Catalog/Pages 2 0 R>>", b"<</Type/Pages/Kids[3 0 R]/Count 1>>", b"<</Type/Page/Parent 2 0 R/MediaBox[0 0 300 300]/Contents 4 0 R/Resources<</Font<</F1<</Type/Font/Subtype/Type1/BaseFont/Helvetica>>>>>>>>", b"<</Length 43>>stream\nBT /F1 24 Tf 50 150 Td (Hello page) Tj ET   \nendstream"]
out = b"%PDF-1.4\n"; off = []
for i, o in enumerate(objs, 1): off.append(len(out)); out += b"%d 0 obj" % i + o + b"endobj\n"
x = len(out); out += b"xref\n0 5\n0000000000 65535 f \n" + b"".join(b"%010d 00000 n \n" % o for o in off) + b"trailer<</Size 5/Root 1 0 R>>\nstartxref\n%d\n%%%%EOF" % x
open(j("doc.pdf"), "wb").write(out)
with zipfile.ZipFile(j("doc.docx"), "w") as q:
    q.writestr("[Content_Types].xml", '<?xml version="1.0"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="xml" ContentType="application/xml"/><Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/></Types>')
    q.writestr("word/document.xml", '<?xml version="1.0"?><w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body><w:p><w:r><w:t>Hello</w:t></w:r></w:p></w:body></w:document>')
