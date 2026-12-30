// Makes a secret code that unlocks a title. The code itself never goes in the game: the game only holds a locked key that the code opens.
// Usage: node tools/make-title-code.js owner "the secret code"      then put the printed line in SECRETS in src/game.html
const {webcrypto:c}=require('crypto'),[,,title,code]=process.argv,b=v=>Buffer.from(v).toString('base64');
if(!title||!code){console.log('Usage: node tools/make-title-code.js <title> "<code>"');process.exit(1);}
(async()=>{
  const pair=await c.subtle.generateKey({name:'ECDSA',namedCurve:'P-256'},true,['sign','verify']),s=c.getRandomValues(new Uint8Array(16)),iv=c.getRandomValues(new Uint8Array(12));
  const base=await c.subtle.importKey('raw',new TextEncoder().encode(code.trim().toLowerCase()),'PBKDF2',false,['deriveKey']);
  const key=await c.subtle.deriveKey({name:'PBKDF2',hash:'SHA-256',salt:s,iterations:600000},base,{name:'AES-GCM',length:256},false,['encrypt']);
  const box=await c.subtle.encrypt({name:'AES-GCM',iv},key,await c.subtle.exportKey('pkcs8',pair.privateKey));
  console.log(`{t:'${title}',s:'${b(s)}',iv:'${b(iv)}',box:'${b(box)}',pub:'${b(await c.subtle.exportKey('raw',pair.publicKey))}'}`);
})();
