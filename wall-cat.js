const PHRASES=['Мрр.','Где моя рыба?','Не забудь про налоги.','Ещё один пост?','Я слежу за тобой.','Мяу.','Тут уютно.','Почеши за ушком.','Стена — это жизнь.','Тише, я читаю.'];
const sleep=ms=>new Promise(resolve=>setTimeout(resolve,ms));
const safeStorage={get(key){try{return localStorage.getItem(key);}catch{return null;}},set(key,value){try{localStorage.setItem(key,value);}catch{}}};

function frame(eyes='o.o',extra='',tail='',paws=' /     \\',hat=''){
  return `${hat?hat+'\n':''}  /\\_/\\\n ( ${eyes} )${extra}\n  > ^ <${tail}\n${paws}`;
}

export function mountWallCat(host,{user}={}){
  const page=host.querySelector('.wall-page');
  if(!page)return null;
  const wrap=document.createElement('div');
  wrap.className='wall-cat';
  wrap.setAttribute('aria-hidden','true');
  wrap.innerHTML='<button type="button" class="wall-cat-hide" data-cat-hide title="Спрятать котика">×</button><span class="wall-cat-bubble" data-cat-bubble></span><pre class="wall-cat-art" data-cat-art></pre><button type="button" class="wall-cat-show" data-cat-show title="Позвать котика">🐾</button>';
  page.append(wrap);
  const art=wrap.querySelector('[data-cat-art]'),bubble=wrap.querySelector('[data-cat-bubble]');
  const hide=wrap.querySelector('[data-cat-hide]'),show=wrap.querySelector('[data-cat-show]');
  let mode='idle',eyes='o.o',petCount=Number(safeStorage.get('fauxlore-wall-cat-pets')||0),idleTimer=0,timer=0,friend=null,phraseTimer=0,audio=null;
  const purr=()=>{
    try{
      audio??=new (window.AudioContext||window.webkitAudioContext)();
      const osc=audio.createOscillator(),gain=audio.createGain();
      osc.type='sawtooth';osc.frequency.value=58;gain.gain.value=.035;
      osc.connect(gain).connect(audio.destination);osc.start();
      osc.frequency.linearRampToValueAtTime(44,audio.currentTime+.38);
      gain.gain.exponentialRampToValueAtTime(.001,audio.currentTime+.42);
      osc.stop(audio.currentTime+.44);
    }catch{}
  };
  const reduced=window.matchMedia?.('(prefers-reduced-motion: reduce)').matches;
  const isNight=()=>{const h=new Date().getHours();return h<6||h>=23;};
  const isWinter=()=>[11,0,1].includes(new Date().getMonth());
  const scarf=()=>isWinter()?'~':'';
  const hat=()=>user?.role==='admin'?'^':'';
  const render=()=>{
    wrap.classList.toggle('night',isNight());
    wrap.classList.toggle('admin',user?.role==='admin');
    const base={sleep:frame('-.-',' z'),dance:frame('^.^',' ♪',' ~',' \\ / \\ /'),love:frame('♥.♥',' ♥'),read:frame(eyes,' [=]'),stamp:frame('¬.¬',' ✔'),stampBad:frame('¬.¬',' ✖'),rave:frame('★.★',' ♪♥')}[mode];
    art.textContent=base||frame(eyes,scarf(),'',undefined,hat());
  };
  const setMode=(next,ms=0)=>{mode=next;render();if(ms)setTimeout(()=>{if(mode===next){mode='idle';render();}},ms);};
  const say=text=>{bubble.textContent=text;bubble.classList.add('visible');clearTimeout(phraseTimer);phraseTimer=setTimeout(()=>bubble.classList.remove('visible'),2600);};
  const wake=()=>{clearTimeout(idleTimer);idleTimer=setTimeout(()=>setMode('sleep'),15000);if(mode==='sleep')setMode('idle');};
  const dance=(text='')=>{setMode('dance',1800);if(text)say(text);};
  const fish=()=>{
    for(let i=0;i<8;i++){const fishEl=document.createElement('span');fishEl.className='wall-cat-fish';fishEl.textContent=i%2?'>':'<';fishEl.style.setProperty('--x',`${Math.random()*120-60}px`);fishEl.style.setProperty('--y',`${-40-Math.random()*80}px`);fishEl.style.setProperty('--d',`${0.6+Math.random()*0.8}s`);wrap.append(fishEl);setTimeout(()=>fishEl.remove(),1800);}
  };
  const paw=()=>{
    const print=document.createElement('span');print.className='wall-cat-paw';print.textContent='•';print.style.setProperty('--x',`${Math.random()*60-30}px`);page.append(print);setTimeout(()=>print.remove(),2600);
  };
  const friendCat=()=>{
    if(friend)friend.remove();
    friend=document.createElement('div');friend.className='wall-cat wall-cat-friend';friend.innerHTML='<pre class="wall-cat-art">  /\\_/\\\n ( o.o )\n  > ^ <\n /     \\</pre>';wrap.after(friend);
    setTimeout(()=>{friend?.remove();friend=null;},8000);
  };
  const setHidden=hidden=>{wrap.classList.toggle('is-hidden',hidden);safeStorage.set('fauxlore-wall-cat-hidden',hidden?'1':'0');};
  setHidden(safeStorage.get('fauxlore-wall-cat-hidden')==='1');
  if(safeStorage.get('fauxlore-wall-cat-fish')==='1'){safeStorage.set('fauxlore-wall-cat-fish','0');setTimeout(fish,300);}
  hide.onclick=()=>{setHidden(true);say('Мяу...');};
  show.onclick=()=>{setHidden(false);wake();say('Я вернулся!');};
  wrap.addEventListener('pointerenter',wake);
  wrap.addEventListener('click',event=>{
    if(event.target.closest('button'))return;
    wake();petCount+=1;safeStorage.set('fauxlore-wall-cat-pets',String(petCount));
    if(petCount%5===0)purr();
    if(petCount%10===0){dance('Муррр!');}else{say(PHRASES[petCount%PHRASES.length]);setMode('love',900);}
  });
  wrap.addEventListener('dblclick',()=>{dance('Дискотека!');fish();});
  document.addEventListener('mousemove',event=>{
    if(!wrap.isConnected)return;
    const rect=art.getBoundingClientRect();
    const dx=event.clientX-(rect.left+rect.width/2);
    eyes=dx<-12?'o.O':dx>12?'O.o':'o.o';
    if(mode==='idle')render();
  });
  window.addEventListener('wall:cat',event=>{
    const detail=event.detail||{};wake();
    if(detail.type==='like')setMode('love',1200);
    else if(detail.type==='post')dance('Новый пост!');
    else if(detail.type==='verdict'){mode=detail.ok===false?'stampBad':'stamp';render();setTimeout(()=>setMode('idle'),1600);}
    else if(detail.type==='rank'){fish();dance('Рыбка!');}
    else if(detail.type==='adminReply')friendCat();
    else if(detail.type==='read')setMode('read',2000);
  });
  const onScroll=()=>{if(!wrap.isConnected)return;wrap.classList.toggle('walk-left',window.scrollY%2===0);paw();};
  window.addEventListener('scroll',onScroll,{passive:true});
  page.querySelectorAll('.wall-post').forEach(post=>post.addEventListener('mouseenter',()=>setMode('read',1600)));
  let secret='';
  document.addEventListener('keydown',event=>{
    if(event.key.length!==1)return;
    secret=(secret+event.key.toLowerCase()).slice(-3);
    if(secret==='мяу'){setMode('rave',2500);fish();say('Мяу-мяу!');secret='';}
  });
  if(!reduced)timer=setInterval(()=>{if(!wrap.isConnected){clearInterval(timer);return;}if(mode==='idle'){eyes=eyes==='o.o'?'o.O':eyes==='o.O'?'O.o':'o.o';render();}},900);
  wake();render();
  const postCount=page.querySelectorAll('.wall-post').length;
  if(postCount===0)setMode('sleep');
  else if(postCount>=3)dance('Стена кипит!');
  return {destroy(){clearInterval(timer);clearTimeout(idleTimer);wrap.remove();friend?.remove();}};
}
