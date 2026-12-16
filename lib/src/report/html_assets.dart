// The approved HTML report design (design/report-sample.html, MASTER §7):
// its stylesheet, icon sprite and script, copied unchanged. The markup that
// uses them is built in html_report.dart.

/// Light and dark tokens, layout, mobile and print rules.
const htmlCss = r'''
:root{
  --bg:#F8FAFC;--card:#FFFFFF;--sunken:#F1F5F9;--text:#0F172A;--muted:#475569;--border:#E2E8F0;--control:#64748B;
  --accent:#15803D;--on-accent:#FFFFFF;--accent-tint:#E0F7E8;--blocker-fill:#DC2626;--on-blocker:#FFFFFF;
  --blocker-text:#B91C1C;--blocker-tint:#FDE5E5;--focus:#2563EB;
  --s2:#166534;--s2t:#E0F7E8;--s3:#1D4ED8;--s3t:#E4EEFE;--s4:#92400E;--s4t:#FEF1DD;--s5:#B91C1C;--s5t:#FDE5E5;
  --shadow:0 1px 2px rgba(15,23,42,.06),0 4px 12px rgba(15,23,42,.05);
  --sans:"IBM Plex Sans","IBM Plex Sans Arabic","Segoe UI",Roboto,"Noto Sans","Noto Sans Arabic",Tahoma,system-ui,sans-serif;
  --mono:"JetBrains Mono","Cascadia Mono",ui-monospace,SFMono-Regular,Consolas,"Liberation Mono",monospace;
  color-scheme:light;
}
@media (prefers-color-scheme:dark){:root:not([data-theme=light]){
  --bg:#0F172A;--card:#1E293B;--sunken:#0F172A;--text:#F8FAFC;--muted:#94A3B8;--border:#334155;--control:#64748B;
  --accent:#22C55E;--on-accent:#0F172A;--accent-tint:#122F31;--blocker-text:#F87171;--blocker-tint:#3A2433;--focus:#60A5FA;
  --s2:#4ADE80;--s2t:#173A36;--s3:#60A5FA;--s3t:#233759;--s4:#FBBF24;--s4t:#403C33;--s5:#F87171;--s5t:#3F2D3C;
  --shadow:0 1px 2px rgba(0,0,0,.3);color-scheme:dark}}
:root[data-theme=dark]{
  --bg:#0F172A;--card:#1E293B;--sunken:#0F172A;--text:#F8FAFC;--muted:#94A3B8;--border:#334155;--control:#64748B;
  --accent:#22C55E;--on-accent:#0F172A;--accent-tint:#122F31;--blocker-text:#F87171;--blocker-tint:#3A2433;--focus:#60A5FA;
  --s2:#4ADE80;--s2t:#173A36;--s3:#60A5FA;--s3t:#233759;--s4:#FBBF24;--s4t:#403C33;--s5:#F87171;--s5t:#3F2D3C;
  --shadow:0 1px 2px rgba(0,0,0,.3);color-scheme:dark}
*{box-sizing:border-box}
html{background:var(--bg);color:var(--text);font:400 15px/1.55 var(--sans);-webkit-text-size-adjust:100%}
body{margin:0}
.wrap{max-width:1240px;margin:0 auto;padding:0 32px}
a{color:inherit}
code,pre,.mono{font-family:var(--mono);font-size:13px}
.ic{width:20px;height:20px;fill:currentColor;flex:none;vertical-align:-4px}
.ic.sm{width:16px;height:16px;vertical-align:-3px}
:focus-visible{outline:2px solid var(--focus);outline-offset:2px;border-radius:6px}
.skip{position:absolute;inset-inline-start:16px;top:-60px;background:var(--card);padding:8px 12px;border-radius:8px;z-index:20}
.skip:focus{top:12px}
.sr{position:absolute;width:1px;height:1px;overflow:hidden;clip:rect(0 0 0 0);white-space:nowrap}
/* header */
header.top{padding:40px 0 24px}
.brand{display:flex;align-items:center;gap:10px;color:var(--muted);font:500 13px var(--mono)}
.brand::before{content:"";width:32px;height:4px;border-radius:2px;background:var(--accent)}
h1{font-size:32px;line-height:1.2;margin:8px 0 2px;font-weight:700}
.sub{color:var(--muted);font-size:17px;font-weight:600;margin:0}
.meta{display:grid;grid-template-columns:repeat(4,minmax(0,1fr));gap:16px 24px;margin:24px 0 0;padding:20px 0;
  border-top:1px solid var(--border);border-bottom:1px solid var(--border)}
.meta dt{color:var(--muted);font-size:12.5px;font-weight:500}
.meta dd{margin:2px 0 0;font-weight:500}
.redact{display:inline-flex;align-items:center;gap:6px}
.redact.off{color:var(--s4);font-weight:600}
.stats{display:grid;grid-template-columns:repeat(6,minmax(0,1fr));gap:12px;margin:24px 0 0;padding:0;list-style:none}
.stats li{background:var(--card);border:1px solid var(--border);border-radius:12px;padding:14px 16px}
.stats b{display:block;font-size:28px;line-height:1.1}
.stats span{font-size:13px;font-weight:500}
.stats .blk{background:var(--blocker-tint);border-color:var(--blocker-text)}
/* toolbar */
.toolbar{position:sticky;top:0;z-index:10;background:color-mix(in srgb,var(--bg) 92%,transparent);
  backdrop-filter:blur(6px);border-bottom:1px solid var(--border)}
.toolbar .wrap{display:flex;flex-wrap:wrap;align-items:center;gap:8px 12px;padding-block:12px}
.toolbar .label{font-size:13px;font-weight:600;color:var(--muted);margin-inline-end:4px}
.btn{display:inline-flex;align-items:center;gap:8px;min-height:44px;padding:0 14px;border-radius:10px;border:1px solid var(--control);
  background:var(--card);color:var(--text);font:600 14px var(--sans);cursor:pointer}
.btn:hover{background:var(--sunken)}
.btn[aria-pressed=true]{background:var(--accent-tint);border-color:var(--accent);color:var(--text)}
.btn[aria-pressed=true] .ic{color:var(--accent)}
.btn .n{font:600 12px var(--mono);color:var(--muted)}
.btn.ghost{border-color:transparent;background:transparent;color:var(--accent)}
.btn.ghost:hover{background:var(--sunken)}
.spacer{flex:1}
#count{font-size:13px;color:var(--muted)}
select{min-height:44px;border-radius:10px;border:1px solid var(--control);background:var(--card);color:var(--text);
  font:500 14px var(--sans);padding:0 10px}
/* contents */
h2{font-size:20px;margin:32px 0 12px}
table.toc{width:100%;border-collapse:collapse;background:var(--card);border:1px solid var(--border);border-radius:12px;overflow:hidden}
.toc th{background:var(--sunken);color:var(--muted);font-size:12.5px;font-weight:600;text-align:start;padding:10px 14px}
.toc td{padding:10px 14px;border-top:1px solid var(--border);vertical-align:middle}
.toc td a{font-family:var(--mono);font-size:13px;text-decoration:none;font-weight:500}
.toc td a:hover{text-decoration:underline}
.flags{display:flex;flex-wrap:wrap;gap:6px}
/* chips */
.chip{display:inline-flex;align-items:center;gap:4px;height:24px;padding:0 8px;border-radius:6px;font-size:12.5px;font-weight:600;white-space:nowrap}
.chip .ic{width:16px;height:16px;vertical-align:0}
.c-blk{background:var(--blocker-fill);color:var(--on-blocker)}
.c-2{background:var(--s2t);color:var(--s2)}.c-3{background:var(--s3t);color:var(--s3)}
.c-4{background:var(--s4t);color:var(--s4)}.c-5{background:var(--s5t);color:var(--s5)}
.chip.cause{box-shadow:inset 0 0 0 1px currentColor}
.chip.unknown{background:var(--sunken);color:var(--muted)}
.chip.who{background:var(--sunken);color:var(--text);white-space:normal;height:auto;min-height:24px}
/* capture */
section.capture{background:var(--card);border:1px solid var(--border);border-radius:16px;box-shadow:var(--shadow);margin:24px 0;padding:24px;scroll-margin-top:84px}
.cap-head{display:flex;flex-wrap:wrap;align-items:center;gap:8px 12px}
.cap-head h3{margin:0;font-size:20px}
.cap-head time{margin-inline-start:auto;color:var(--muted);font-size:13px}
.route{display:block;margin:4px 0 0;font:500 15px var(--mono)}
.cap-body{display:grid;grid-template-columns:200px minmax(0,1fr);gap:24px;margin-top:20px}
.shot{margin:0}
.shot button{display:block;padding:0;border:1px solid var(--border);border-radius:10px;overflow:hidden;background:#fff;cursor:zoom-in;width:100%}
.shot img{display:block;width:100%;height:auto}
.shot figcaption{font-size:12px;color:var(--muted);margin-top:6px}
.facts dt{color:var(--muted);font-size:12.5px;font-weight:600;margin-top:14px}
.facts dt:first-child{margin-top:0}
.facts dd{margin:4px 0 0}
.facts ul{list-style:none;margin:0;padding:0;display:grid;gap:6px}
.facts li{display:flex;flex-wrap:wrap;align-items:center;gap:6px 8px}
.i-2{color:var(--muted)}.i-4{color:var(--s4)}.i-5{color:var(--s5)}
.muted{color:var(--muted)}
h4{font-size:16px;margin:28px 0 10px;display:flex;align-items:center;gap:8px}
/* calls */
.calls{list-style:none;margin:0;padding:0;border:1px solid var(--border);border-radius:12px;overflow:hidden}
.calls-head,.call-row{display:grid;grid-template-columns:190px 64px minmax(0,1fr) 220px 84px 40px;gap:12px;align-items:center;padding:0 14px}
.calls-head{background:var(--sunken);color:var(--muted);font-size:12.5px;font-weight:600;min-height:36px}
.call{border-top:1px solid var(--border)}
.call-row{width:100%;min-height:48px;border:0;background:transparent;color:inherit;font:inherit;text-align:start;cursor:pointer}
.call-row .fl{display:flex;flex-wrap:wrap;gap:4px;padding:4px 0}
.call-row .fl .chip{white-space:normal;height:auto;min-height:24px}
.call-row:hover{background:var(--sunken)}
.call-row[aria-expanded=true]{background:var(--sunken)}
.call.failed .call-row[aria-expanded=true]{background:var(--s5t)}
.m{font:600 12.5px var(--mono);color:var(--muted)}
.u{font:400 13px var(--mono);overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
.d{font-size:13px;color:var(--muted);text-align:end;font-variant-numeric:tabular-nums}
.chev{justify-self:end;color:var(--muted);transition:transform .15s}
[aria-expanded=true] .chev{transform:rotate(180deg)}
.call-detail{padding:4px 14px 18px;background:var(--sunken);border-top:1px dashed var(--border)}
.call.failed .call-detail{background:color-mix(in srgb,var(--s5t) 45%,var(--sunken))}
.full-url{display:flex;align-items:flex-start;gap:8px;margin:12px 0}
.full-url code{flex:1;background:var(--card);border:1px solid var(--border);border-radius:8px;padding:10px 12px;word-break:break-all}
.timing{display:flex;flex-wrap:wrap;gap:6px 28px;margin:0 0 4px;font-size:14px}
.timing dt{color:var(--muted);font-weight:500;display:inline}
.timing dd{display:inline;margin:0;margin-inline-start:6px;font-weight:600}
.timing dd.mono{font-weight:500}
.verdict{margin:10px 0 0;font-size:13.5px;font-weight:600}
.dup-hint{display:flex;align-items:center;gap:8px;margin:10px 0 0;color:var(--s4);font-size:13.5px;font-weight:600}
.cols{display:grid;grid-template-columns:minmax(0,1fr) minmax(0,1fr);gap:20px;margin-top:8px}
.cols h5{font-size:13px;text-transform:uppercase;letter-spacing:.04em;color:var(--muted);margin:14px 0 0}
.block{margin-top:10px}
.block-head{display:flex;align-items:center;justify-content:space-between;gap:8px;min-height:40px}
.block-head b{font-size:13.5px}
.block-head .n{font:500 12px var(--mono);color:var(--muted);margin-inline-start:6px}
.copy{min-height:36px;padding:0 10px;font-size:13px}
pre{margin:0;background:var(--card);border:1px solid var(--border);border-radius:8px;padding:10px 12px;overflow-x:auto;
  line-height:1.5;tab-size:2;color:var(--text)}
pre.clamp{max-height:calc(1.5em * 20 + 20px);overflow-y:hidden;position:relative;
  -webkit-mask-image:linear-gradient(to bottom,#000 calc(100% - 3em),transparent);mask-image:linear-gradient(to bottom,#000 calc(100% - 3em),transparent)}
.empty{color:var(--muted);font-style:italic;font-size:13.5px;margin:6px 0 0}
.masked{display:flex;align-items:center;gap:6px;color:var(--muted);font-size:12.5px;margin-top:12px}
.issue,.err{background:var(--card);border:1px solid var(--border);border-radius:12px;padding:14px 16px;margin-top:8px}
.issue p,.err p{margin:0;font-weight:600}
.loc{display:inline-block;margin-top:8px;padding:6px 10px;border-radius:8px;background:var(--sunken);font:500 13px var(--mono)}
.issue .loc{color:var(--s4)}.err .loc{color:var(--s5)}
.err small{display:block;color:var(--muted);font-weight:600;margin-bottom:4px}
.err pre{margin-top:10px;color:var(--muted);font-size:12.5px}
.none{color:var(--muted);margin:4px 0 0}
.backtop{display:inline-flex;align-items:center;gap:6px;margin-top:20px;font-size:13px;color:var(--muted)}
#nothing{padding:40px;text-align:center;color:var(--muted);border:1px dashed var(--control);border-radius:16px;margin:24px 0}
footer{color:var(--muted);font-size:13px;padding:24px 0 48px}
dialog{border:0;border-radius:16px;padding:12px;background:var(--card);color:var(--text);max-width:min(92vw,520px)}
dialog::backdrop{background:rgba(15,23,42,.6)}
dialog img{display:block;max-height:82vh;width:auto;max-width:100%;border-radius:8px;margin:0 auto}
dialog .btn{margin:0 0 10px auto;display:flex}
[hidden]{display:none!important}
@media (max-width:900px){
  .meta{grid-template-columns:repeat(2,minmax(0,1fr))}
  .stats{grid-template-columns:repeat(3,minmax(0,1fr))}
  .cols{grid-template-columns:minmax(0,1fr)}
}
@media (max-width:640px){
  html{font-size:14px}
  .wrap{padding:0 16px}
  h1{font-size:26px}
  .stats b{font-size:22px}
  section.capture{padding:16px;border-radius:12px}
  .cap-body{grid-template-columns:96px minmax(0,1fr);gap:14px}
  .calls-head{display:none}
  .call-row{grid-template-columns:auto auto minmax(0,1fr) 40px;grid-template-areas:"s m d c" "u u u u" "f f f f";gap:4px 8px;padding:10px 14px}
  .call-row .st{grid-area:s}.call-row .m{grid-area:m}.call-row .u{grid-area:u;white-space:normal;word-break:break-all}
  .call-row .d{grid-area:d}.call-row .chev{grid-area:c}.call-row .fl{grid-area:f}.call-row .fl:empty{display:none}
  .toc .t-time{display:none}
  .toolbar .spacer,#themeWrap .label{display:none}
}
@media print{
  html{background:#fff;color:#000;font-size:12px}
  .toolbar,.skip,.copy,.more,.backtop,dialog,.chev{display:none!important}
  .call-detail[hidden]{display:block!important}
  .call-detail{break-inside:avoid}
  pre.clamp{max-height:none;-webkit-mask-image:none;mask-image:none}
  pre{white-space:pre-wrap;word-break:break-all}
  section.capture{box-shadow:none;break-before:page;border:0;padding:0}
  .call-row{min-height:0}
  .call-row[aria-expanded]{background:transparent!important}
}
@media (prefers-reduced-motion:reduce){*{transition:none!important;scroll-behavior:auto!important}}
''';

/// Outlined Material icons used as `<use href="#i-…">`.
const htmlSprite = r'''
<svg width="0" height="0" style="position:absolute" aria-hidden="true"><symbol id="i-flag" viewBox="0 0 24 24"><path d="M12.36 6l.4 2H18v6h-3.36l-.4-2H7V6h5.36M14 4H5v17h2v-7h5.6l.4 2h7V6h-5.6L14 4z"/></symbol><symbol id="i-repeat" viewBox="0 0 24 24"><path d="M7 7h10v3l4-4-4-4v3H5v6h2V7zm10 10H7v-3l-4 4 4 4v-3h12v-6h-2v4z"/></symbol><symbol id="i-error" viewBox="0 0 24 24"><path d="M11 15h2v2h-2zm0-8h2v6h-2zm.99-5C6.47 2 2 6.48 2 12s4.47 10 9.99 10C17.52 22 22 17.52 22 12S17.52 2 11.99 2zM12 20c-4.42 0-8-3.58-8-8s3.58-8 8-8 8 3.58 8 8-3.58 8-8 8z"/></symbol><symbol id="i-warning" viewBox="0 0 24 24"><path d="M12 5.99L19.53 19H4.47L12 5.99M12 2L1 21h22L12 2zm1 14h-2v2h2v-2zm0-6h-2v4h2v-4z"/></symbol><symbol id="i-swap" viewBox="0 0 24 24"><path d="M6.99 11L3 15l3.99 4v-3H14v-2H6.99v-3zM21 9l-3.99-4v3H10v2h7.01v3L21 9z"/></symbol><symbol id="i-expand" viewBox="0 0 24 24"><path d="M16.59 8.59L12 13.17 7.41 8.59 6 10l6 6 6-6z"/></symbol><symbol id="i-copy" viewBox="0 0 24 24"><path d="M16 1H4c-1.1 0-2 .9-2 2v14h2V3h12V1zm3 4H8c-1.1 0-2 .9-2 2v14c0 1.1.9 2 2 2h11c1.1 0 2-.9 2-2V7c0-1.1-.9-2-2-2zm0 16H8V7h11v14z"/></symbol><symbol id="i-lock" viewBox="0 0 24 24"><path d="M18 8h-1V6c0-2.76-2.24-5-5-5S7 3.24 7 6v2H6c-1.1 0-2 .9-2 2v10c0 1.1.9 2 2 2h12c1.1 0 2-.9 2-2V10c0-1.1-.9-2-2-2zM9 6c0-1.66 1.34-3 3-3s3 1.34 3 3v2H9V6zm9 14H6V10h12v10zm-6-3c1.1 0 2-.9 2-2s-.9-2-2-2-2 .9-2 2 .9 2 2 2z"/></symbol><symbol id="i-visibility" viewBox="0 0 24 24"><path d="M12 6c3.79 0 7.17 2.13 8.82 5.5C19.17 14.87 15.79 17 12 17s-7.17-2.13-8.82-5.5C4.83 8.13 8.21 6 12 6m0-2C7 4 2.73 7.11 1 11.5 2.73 15.89 7 19 12 19s9.27-3.11 11-7.5C21.27 7.11 17 4 12 4zm0 5c1.38 0 2.5 1.12 2.5 2.5S13.38 14 12 14s-2.5-1.12-2.5-2.5S10.62 9 12 9m0-2c-2.48 0-4.5 2.02-4.5 4.5S9.52 16 12 16s4.5-2.02 4.5-4.5S14.48 7 12 7z"/></symbol><symbol id="i-print" viewBox="0 0 24 24"><path d="M19 8h-1V3H6v5H5c-1.66 0-3 1.34-3 3v6h4v4h12v-4h4v-6c0-1.66-1.34-3-3-3zM8 5h8v3H8V5zm8 12v2H8v-4h8v2zm2-2v-2H6v2H4v-4c0-.55.45-1 1-1h14c.55 0 1 .45 1 1v4h-2z"/></symbol><symbol id="i-unfold" viewBox="0 0 24 24"><path d="M12 5.83L15.17 9l1.41-1.41L12 3 7.41 7.59 8.83 9 12 5.83zm0 12.34L8.83 15l-1.41 1.41L12 21l4.59-4.59L15.17 15 12 18.17z"/></symbol><symbol id="i-check" viewBox="0 0 24 24"><path d="M9 16.17L4.83 12l-1.42 1.41L9 19 21 7l-1.41-1.41z"/></symbol><symbol id="i-close" viewBox="0 0 24 24"><path d="M19 6.41L17.59 5 12 10.59 6.41 5 5 6.41 10.59 12 5 17.59 6.41 19 12 13.41 17.59 19 19 17.59 13.41 12z"/></symbol><symbol id="i-up" viewBox="0 0 24 24"><path d="M4 12l1.41 1.41L11 7.83V20h2V7.83l5.58 5.59L20 12l-8-8-8 8z"/></symbol></svg>
''';

/// Filters, expanding requests, copy, show all lines, theme, print and the
/// screenshot dialog. Reads its labels from the `i18n` JSON block.
const htmlScript = r'''
(function(){
  var T = JSON.parse(document.getElementById('i18n').textContent);
  var root = document.documentElement;
  var live = document.getElementById('live');
  function say(m){ live.textContent=''; setTimeout(function(){ live.textContent=m; }, 30); }
  function setOpen(btn, open){
    btn.setAttribute('aria-expanded', open ? 'true':'false');
    btn.querySelector('.sr').textContent = open ? T.hide_req : T.show_req;
    document.getElementById(btn.getAttribute('aria-controls')).hidden = !open;
  }
  document.addEventListener('click', function(e){
    var b = e.target.closest('button'); if(!b) return;
    if(b.classList.contains('call-row')){ setOpen(b, b.getAttribute('aria-expanded')!=='true'); return; }
    if(b.classList.contains('copy')){
      var el = document.getElementById(b.dataset.copy), txt = el.innerText;
      var ok = function(){ say(T.copied); var l=b.querySelector('.lbl'); var o=l.textContent; l.textContent='✓ '+o; setTimeout(function(){l.textContent=o;},1200); };
      if(navigator.clipboard && window.isSecureContext){ navigator.clipboard.writeText(txt).then(ok, function(){ fallback(txt) ? ok() : say(T.copy_failed); }); }
      else { fallback(txt) ? ok() : say(T.copy_failed); }
      return;
    }
    if(b.classList.contains('more')){
      var pre = document.getElementById(b.getAttribute('aria-controls'));
      var open = b.getAttribute('aria-expanded')!=='true';
      pre.classList.toggle('clamp', !open); b.setAttribute('aria-expanded', open?'true':'false');
      b.querySelector('.lbl').textContent = open ? T.show_less : b.dataset.label; return;
    }
    if(b.id==='expandAll'){
      var anyClosed = document.querySelector('.call:not([hidden]) .call-row[aria-expanded=false]');
      document.querySelectorAll('.call:not([hidden]) .call-row').forEach(function(r){ setOpen(r, !!anyClosed); });
      b.querySelector('.lbl').textContent = anyClosed ? T.collapse_all : T.expand_all; return;
    }
    if(b.id==='print'){ document.querySelectorAll('.call-row').forEach(function(r){ r.dataset.was=r.getAttribute('aria-expanded'); }); window.print(); return; }
    if(b.classList.contains('zoom')){ var d=document.getElementById('shotDlg'); d.querySelector('img').src=b.querySelector('img').src;
      d.querySelector('img').alt=b.querySelector('img').alt; d.showModal(); return; }
    if(b.id==='closeDlg'){ document.getElementById('shotDlg').close(); return; }
    if(b.dataset.filter){ b.setAttribute('aria-pressed', b.getAttribute('aria-pressed')==='true'?'false':'true'); applyFilters(); }
  });
  function fallback(txt){
    var ta=document.createElement('textarea'); ta.value=txt; ta.setAttribute('readonly',''); ta.style.position='fixed'; ta.style.opacity='0';
    document.body.appendChild(ta); ta.select(); var ok=false; try{ ok=document.execCommand('copy'); }catch(_){}
    document.body.removeChild(ta); return ok;
  }
  function on(f){ return document.querySelector('[data-filter='+f+']').getAttribute('aria-pressed')==='true'; }
  function applyFilters(){
    var fb=on('blockers'), ff=on('failed'), fd=on('dups'), shown=0, total=0;
    document.querySelectorAll('section.capture').forEach(function(s){
      total++;
      var calls = s.querySelectorAll('.call'), visibleCalls=0;
      calls.forEach(function(c){
        var keep = (!ff || c.classList.contains('failed')) && (!fd || c.classList.contains('dup'));
        c.hidden = !keep; if(keep) visibleCalls++;
      });
      var keepS = (!fb || s.dataset.blocker==='1') && (!(ff||fd) || visibleCalls>0);
      s.hidden = !keepS; if(keepS) shown++;
      var row = document.querySelector('tr[data-for='+s.id+']'); if(row) row.hidden = !keepS;
    });
    document.getElementById('nothing').hidden = shown>0;
    var msg = T.showing.replace('{n}', shown).replace('{t}', total);
    document.getElementById('count').textContent = msg; say(msg);
  }
  document.getElementById('theme').addEventListener('change', function(e){
    if(e.target.value==='auto') root.removeAttribute('data-theme'); else root.setAttribute('data-theme', e.target.value);
  });
  // review / screenshot parameters
  var q = new URLSearchParams(location.search);
  if(q.get('theme')){ root.setAttribute('data-theme', q.get('theme')); document.getElementById('theme').value=q.get('theme'); }
  (q.get('filter')||'').split(',').filter(Boolean).forEach(function(f){ var b=document.querySelector('[data-filter='+f+']'); if(b) b.setAttribute('aria-pressed','true'); });
  if(q.get('filter')) applyFilters();
  (q.get('open')||'').split(',').filter(Boolean).forEach(function(id){ var b=document.querySelector('[aria-controls='+id+'-d]'); if(b) setOpen(b,true); });
  if(q.get('focus')){ // review frames: show one capture right under the toolbar
    document.querySelector('header.top').hidden=true; document.getElementById('contents').hidden=true;
    document.querySelector('table.toc').hidden=true;
    document.querySelectorAll('section.capture').forEach(function(s){ s.hidden = s.id!==q.get('focus'); }); }
  if(q.get('scroll')){ var t=document.getElementById(q.get('scroll')); if(t){ t.scrollIntoView(); } }
})();
''';
