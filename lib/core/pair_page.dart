// The page the phone opens when it scans the code, and the script it runs.
// Split from pair.dart, which serves it.

/// Runs in the phone's browser: `crypto.subtle` needs https, so these are written
/// out. `seal` must stay the mirror of [openPairMessage]. A test runs it in node.
const pairCryptoJs = r'''
var K=new Uint32Array([0x428a2f98,0x71374491,0xb5c0fbcf,0xe9b5dba5,0x3956c25b,0x59f111f1,0x923f82a4,0xab1c5ed5,0xd807aa98,0x12835b01,0x243185be,0x550c7dc3,0x72be5d74,0x80deb1fe,0x9bdc06a7,0xc19bf174,
0xe49b69c1,0xefbe4786,0x0fc19dc6,0x240ca1cc,0x2de92c6f,0x4a7484aa,0x5cb0a9dc,0x76f988da,0x983e5152,0xa831c66d,0xb00327c8,0xbf597fc7,0xc6e00bf3,0xd5a79147,0x06ca6351,0x14292967,
0x27b70a85,0x2e1b2138,0x4d2c6dfc,0x53380d13,0x650a7354,0x766a0abb,0x81c2c92e,0x92722c85,0xa2bfe8a1,0xa81a664b,0xc24b8b70,0xc76c51a3,0xd192e819,0xd6990624,0xf40e3585,0x106aa070,
0x19a4c116,0x1e376c08,0x2748774c,0x34b0bcb5,0x391c0cb3,0x4ed8aa4a,0x5b9cca4f,0x682e6ff3,0x748f82ee,0x78a5636f,0x84c87814,0x8cc70208,0x90befffa,0xa4506ceb,0xbef9a3f7,0xc67178f2]);
function rr(x,n){return (x>>>n)|(x<<(32-n))}
function join(a,b){var c=new Uint8Array(a.length+b.length);c.set(a);c.set(b,a.length);return c}
function sha256(m){
  var h=new Uint32Array([0x6a09e667,0xbb67ae85,0x3c6ef372,0xa54ff53a,0x510e527f,0x9b05688c,0x1f83d9ab,0x5be0cd19]);
  var l=m.length,n=((l+72)>>6)<<6,b=new Uint8Array(n),d=new DataView(b.buffer),w=new Uint32Array(64),i,o;
  b.set(m);b[l]=128;d.setUint32(n-8,Math.floor(l/536870912));d.setUint32(n-4,(l<<3)>>>0);
  for(o=0;o<n;o+=64){
    for(i=0;i<16;i++)w[i]=d.getUint32(o+i*4);
    for(i=16;i<64;i++){var x=w[i-15],y=w[i-2];w[i]=w[i-16]+(rr(x,7)^rr(x,18)^(x>>>3))+w[i-7]+(rr(y,17)^rr(y,19)^(y>>>10))}
    var s=new Uint32Array(h);
    for(i=0;i<64;i++){
      var a=s[0],e=s[4];
      var t=s[7]+(rr(e,6)^rr(e,11)^rr(e,25))+((e&s[5])^(~e&s[6]))+K[i]+w[i];
      var u=(rr(a,2)^rr(a,13)^rr(a,22))+((a&s[1])^(a&s[2])^(s[1]&s[2]));
      s[7]=s[6];s[6]=s[5];s[5]=s[4];s[4]=s[3]+t;s[3]=s[2];s[2]=s[1];s[1]=s[0];s[0]=t+u;
    }
    for(i=0;i<8;i++)h[i]+=s[i];
  }
  var r=new Uint8Array(32),v=new DataView(r.buffer);
  for(i=0;i<8;i++)v.setUint32(i*4,h[i]);
  return r;
}
function hmac(k,m){
  var p=new Uint8Array(64),q=new Uint8Array(64),i;
  if(k.length>64)k=sha256(k);
  for(i=0;i<64;i++){var c=i<k.length?k[i]:0;p[i]=c^54;q[i]=c^92}
  return sha256(join(q,sha256(join(p,m))));
}
function chacha(k,n,t){
  var o=new Uint8Array(t.length),s=new Uint32Array(16),x=new Uint32Array(16),i,p,c=1;
  var kv=new DataView(k.buffer,k.byteOffset,32),nv=new DataView(n.buffer,n.byteOffset,12);
  s[0]=0x61707865;s[1]=0x3320646e;s[2]=0x79622d32;s[3]=0x6b206574;
  for(i=0;i<8;i++)s[4+i]=kv.getUint32(i*4,true);
  for(i=0;i<3;i++)s[13+i]=nv.getUint32(i*4,true);
  function rl(v,b){return (v<<b)|(v>>>(32-b))}
  function q(a,b,c,d){
    x[a]+=x[b];x[d]=rl(x[d]^x[a],16);x[c]+=x[d];x[b]=rl(x[b]^x[c],12);
    x[a]+=x[b];x[d]=rl(x[d]^x[a],8);x[c]+=x[d];x[b]=rl(x[b]^x[c],7);
  }
  for(p=0;p<t.length;p+=64){
    s[12]=c++;x.set(s);
    for(i=0;i<10;i++){q(0,4,8,12);q(1,5,9,13);q(2,6,10,14);q(3,7,11,15);q(0,5,10,15);q(1,6,11,12);q(2,7,8,13);q(3,4,9,14)}
    for(i=0;i<16;i++)x[i]+=s[i];
    for(i=0;i<64&&p+i<t.length;i++)o[p+i]=t[p+i]^((x[i>>2]>>>((i&3)*8))&255);
  }
  return o;
}
function seal(key,nonce,plain){
  var te=new TextEncoder(),e=hmac(key,te.encode('vesper pair enc')),m=hmac(key,te.encode('vesper pair mac'));
  var head=join(nonce,chacha(e,nonce,plain));
  return join(head,hmac(m,head));
}
function fromText(s){
  var a='0123456789abcdefghjkmnpqrstvwxyz',o=[],v=0,n=0,i,c;
  s=s.toLowerCase();
  for(i=0;i<s.length;i++){c=a.indexOf(s[i]);if(c<0)return null;v=(v<<5)|c;n+=5;if(n>=8){n-=8;o.push((v>>n)&255);v&=(1<<n)-1}}
  return new Uint8Array(o);
}
function pad(b){
  var r=new Uint8Array(Math.ceil((b.length+1)/512)*512).fill(32);
  r.set(b);
  return r;
}
''';

// Inputs have no name, so a form that somehow submitted itself would carry
// nothing, and the password can never reach a URL.
const _pageScript = r'''
(function(){
  var $=function(i){return document.getElementById(i)},msg=$('msg'),go=$('go'),form=$('form'),key=fromText(location.hash.slice(1));
  function say(t){msg.textContent=t}
  if(!key||key.length!==32||!window.crypto||!crypto.getRandomValues||!window.fetch||!window.TextEncoder){
    go.disabled=true;
    say('This page needs the whole address. Scan the code in Vesper again.');
    return;
  }
  function value(i){return $(i).value}
  function send(e){
    e.preventDefault();
    var link=value('link').trim(),server=value('server').trim(),user=value('user').trim(),pass=value('pass');
    if(!link&&!server)return say('Paste a link, or enter your server, username and password.');
    if(!link&&(!user||!pass))return say('Enter your username and password.');
    var plain=new TextEncoder().encode(JSON.stringify({link:link,server:server,user:user,pass:pass,guide:value('guide').trim()}));
    if(plain.length>12000)return say('That is too long for Vesper to read.');
    go.disabled=true;
    say('Sending');
    // Padded, so the length on the wire doesn't give away the password's length.
    fetch(location.pathname,{method:'POST',cache:'no-store',body:seal(key,crypto.getRandomValues(new Uint8Array(12)),pad(plain))}).then(function(r){
      return r.ok?r.json():{ok:false,fix:'This code has stopped working. Show a new code in Vesper and scan it again.'};
    }).then(function(a){
      go.disabled=false;
      if(!a.ok)return say(a.fix);
      form.reset();
      key.fill(0);
      history.replaceState(null,'',location.pathname);
      form.hidden=true;
      $('done').hidden=false;
    }).catch(function(){
      go.disabled=false;
      say('Vesper did not answer. Check that this phone is on the same Wi-Fi, then try again.');
    });
  }
  form.addEventListener('submit',send);
})();
''';

// The sign-in page's script: the same sealing, with a username and password.
const _accountScript = r'''
(function(){
  var $=function(i){return document.getElementById(i)},msg=$('msg'),go=$('go'),form=$('form'),key=fromText(location.hash.slice(1));
  function say(t){msg.textContent=t}
  if(!key||key.length!==32||!window.crypto||!crypto.getRandomValues||!window.fetch||!window.TextEncoder){
    go.disabled=true;
    say('This page needs the whole address. Scan the code in Vesper again.');
    return;
  }
  function send(e){
    e.preventDefault();
    var name=$('user').value.trim(),pass=$('pass').value;
    if(!name||!pass)return say('Enter your username and password.');
    var plain=new TextEncoder().encode(JSON.stringify({kind:'account',name:name,pass:pass}));
    if(plain.length>12000)return say('That is too long for Vesper to read.');
    go.disabled=true;
    say('Sending');
    fetch(location.pathname,{method:'POST',cache:'no-store',body:seal(key,crypto.getRandomValues(new Uint8Array(12)),pad(plain))}).then(function(r){
      return r.ok?r.json():{ok:false,fix:'This code has stopped working. Show a new code in Vesper and scan it again.'};
    }).then(function(a){
      go.disabled=false;
      if(!a.ok)return say(a.fix);
      form.reset();
      key.fill(0);
      history.replaceState(null,'',location.pathname);
      form.hidden=true;
      $('done').hidden=false;
    }).catch(function(){
      go.disabled=false;
      say('Vesper did not answer. Check that this phone is on the same Wi-Fi, then try again.');
    });
  }
  form.addEventListener('submit',send);
})();
''';

/// The page the phone opens. Colors come in from `look.dart`, because `core`
/// can't import it. Nothing on the page loads from anywhere else.
/// With [account], the page signs in to a Vesper account instead of adding a source.
String pairPage({required String bg, required String card, required String field, required String text, required String dim, required String bad, bool account = false}) =>
    '''<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><meta name="color-scheme" content="dark"><meta name="referrer" content="no-referrer">
<title>${account ? 'Sign in to Vesper' : 'Add to Vesper'}</title><link rel="icon" href="data:,">
<style>
*{box-sizing:border-box}
[hidden]{display:none!important}
body{margin:0;min-height:100vh;background:$bg;color:$text;font:17px/1.4 -apple-system,system-ui,"Segoe UI",Roboto,sans-serif;-webkit-text-size-adjust:100%}
main{max-width:440px;margin:0 auto;padding:32px 20px 40px}
h1{font-size:28px;line-height:1.15;font-weight:600;letter-spacing:-.4px;margin:0 0 8px}
p{color:$dim;margin:0 0 24px}
section{background:$card;border-radius:18px;padding:18px;margin-bottom:14px}
label{display:block;font-size:15px;color:$dim;margin-bottom:14px}
label:last-child{margin-bottom:0}
input{display:block;width:100%;margin-top:6px;padding:12px 14px;border:0;border-radius:11px;background:$field;color:$text;font:inherit;outline-offset:1px}
.or{font-size:15px;text-align:center;margin:0 0 14px}
#msg{min-height:24px;color:$bad;margin:0 0 12px}
button{width:100%;padding:14px;border:0;border-radius:22px;background:$text;color:$bg;font:inherit;font-weight:600}
button:disabled{opacity:.4}
</style></head><body><main>
${account ? _accountForm : _sourceForm}
</main><script>$pairCryptoJs${account ? _accountScript : _pageScript}</script></body></html>
''';

const _accountForm = '''<form id="form" autocomplete="off">
<h1>Sign in to Vesper</h1>
<p>Your Vesper account's username and password. They are encrypted on this phone before they are sent.</p>
<section>
<label>Username<input id="user" autocapitalize="off" autocorrect="off" spellcheck="false" autocomplete="off"></label>
<label>Password<input id="pass" type="password" autocomplete="off"></label>
</section>
<div id="msg" role="status"></div>
<button id="go" type="submit">Sign in</button>
</form>
<div id="done" hidden><h1>Sent</h1><p>Look at Vesper: it signs in by itself.</p></div>''';

const _sourceForm = '''<form id="form" autocomplete="off">
<h1>Add your account to Vesper</h1>
<p>What you enter is encrypted on this phone before it is sent.</p>
<section><label>Playlist or account link<input id="link" inputmode="url" autocapitalize="off" autocorrect="off" spellcheck="false" autocomplete="off"></label></section>
<p class="or">or enter your login</p>
<section>
<label>Server address<input id="server" inputmode="url" autocapitalize="off" autocorrect="off" spellcheck="false" autocomplete="off"></label>
<label>Username<input id="user" autocapitalize="off" autocorrect="off" spellcheck="false" autocomplete="off"></label>
<label>Password<input id="pass" type="password" autocomplete="off"></label>
</section>
<section><label>Guide link (optional)<input id="guide" inputmode="url" autocapitalize="off" autocorrect="off" spellcheck="false" autocomplete="off"></label></section>
<div id="msg" role="status"></div>
<button id="go" type="submit">Send to Vesper</button>
</form>
<div id="done" hidden><h1>Sent</h1><p>Go back to Vesper and press Add to finish.</p></div>''';
