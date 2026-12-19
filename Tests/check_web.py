from pathlib import Path
import re, subprocess, tempfile
from html.parser import HTMLParser
root=Path(__file__).resolve().parents[1]
html=(root/'Resources'/'Remote.html').read_text(encoding='utf-8')
class IDs(HTMLParser):
    def __init__(self):
        super().__init__();self.ids=[]
    def handle_starttag(self,tag,attrs):
        self.ids.extend(v for k,v in attrs if k=='id')
parser=IDs(); parser.feed(html)
assert len(set(parser.ids))==len(parser.ids)
js=re.search(r'<script>(.*?)</script>',html,re.S).group(1)
assert set(re.findall(r"\$\('([\w-]+)'\)",js))<=set(parser.ids)
with tempfile.NamedTemporaryFile(suffix='.js',mode='w',encoding='utf-8') as tmp:
    tmp.write(js);tmp.flush();subprocess.run(['node','--check',tmp.name],check=True)
subprocess.run(['node',str(root/'Tests'/'remote_ui_test.cjs')],check=True)
subprocess.run(['node',str(root/'Tests'/'tv_player_test.cjs')],check=True)
print('Web Remote HTML IDs, JavaScript syntax and simulated UI/API checks passed.')
