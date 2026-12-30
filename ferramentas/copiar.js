// Coloca a biblioteca do Supabase e a fonte dentro do app.
const fs=require('fs'),p=require('path'),r=p.join(__dirname,'..'),n=p.join(r,'node_modules');
fs.copyFileSync(p.join(n,'@supabase/supabase-js/dist/umd/supabase.js'),p.join(r,'www/supabase.js'));
fs.copyFileSync(p.join(n,'@fontsource-variable/figtree/files/figtree-latin-wght-normal.woff2'),p.join(r,'www/figtree.woff2'));
fs.copyFileSync(p.join(n,'qrcode-generator/dist/qrcode.js'),p.join(r,'www/qrcode.js'));
