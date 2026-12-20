import {modifierTypes,resourceModifiers,isResourceModifier,resourceModifierPayload,instantModifiers,isInstantModifier,MODIFIER_GROUP_ORDER} from './modifier-catalog.js?v=garrison-verdict-20261208';
import {setupWallEditor,renderWallDocument} from './wall-editor.js?v=wall-list-fix-20261031';
import {wallApi,adminModifiersApi} from './supabase-api.js?v=population-losses-modular-20261220';

const escape=value=>String(value??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const date=value=>{const moment=new Date(value);if(Number.isNaN(moment.getTime()))return '';return `${moment.toLocaleDateString('ru-RU')} ${moment.toLocaleTimeString('ru-RU',{hour:'2-digit',minute:'2-digit'})}`;};
const avatar=(source,name)=>source?`<img class="wall-avatar" src="${escape(source)}" alt="">`:`<span class="wall-avatar wall-avatar-fallback">${escape((name||'?')[0])}</span>`;
const options=(rows,label='name')=>rows.map(row=>`<option value="${Number(row.id)}">${escape(row[label])}</option>`).join('');
const commentReactionButton=(reaction,count,active)=>`<button type="button" class="wall-comment-reaction${active?' active':''}" data-comment-reaction="${reaction}" aria-label="${reaction==='like'?'Нравится':'Не нравится'}" aria-pressed="${active?'true':'false'}"><span class="wall-thumb wall-thumb-${reaction}" aria-hidden="true"></span><span data-reaction-count>${Number(count)||0}</span></button>`;
const plural=(count,one,few,many)=>{const n=Math.abs(Number(count))%100,last=n%10;if(n>10&&n<20)return many;if(last===1)return one;if(last>1&&last<5)return few;return many;};
const firstLine=post=>String(post.body||'').split(/\r?\n/).find(line=>line.trim())||'';
// Свёрнутая карточка поста: название или начало текста, автор, дата, вердикт и судья.
const postSummary=post=>{
  const line=firstLine(post),title=String(post.title||'').trim()||`${line.slice(0,120)}${line.length>120?'…':''}`;
  const badge=post.needs_verdict&&!post.verdict?'<span class="badge">Ожидает вердикта</span>':'';
  const judge=post.role!=='admin'&&post.judge?`<span class="wall-judge">Судья: <strong>${escape(post.judge)}</strong></span>`:'';
  const comments=post.comments?.length?`<span class="wall-post-count">Комментарии · ${post.comments.length}</span>`:'';
  return `<summary class="wall-post-summary"><span class="wall-post-title">${escape(title||'Без названия')}</span><span class="wall-post-meta"><span>${escape(post.author)} · ${date(post.created_at)}</span>${badge}${judge}${comments}</span></summary>`;
};
const composeMarkup=user=>`<div class="wall-actions"><button type="button" data-compose-toggle aria-expanded="false">+ Написать пост</button></div><form class="application-panel wall-compose" hidden><label id="wall-editor-label">Новая запись</label><label class="field wall-title-field"><span>Название поста</span><input name="title" maxlength="200" placeholder="Если пусто, покажем начало текста"></label><div class="wall-toolbar" role="toolbar" aria-label="Форматирование текста"><button type="button" data-command="formatBlock" data-value="p">Текст</button><button type="button" data-command="formatBlock" data-value="h2">Заголовок</button><button type="button" data-command="formatBlock" data-value="h3">Подзаголовок</button><button type="button" data-command="bold" aria-label="Жирный"><strong>Ж</strong></button><button type="button" data-command="italic" aria-label="Курсив"><em>К</em></button><button type="button" data-command="underline" aria-label="Подчёркнутый"><u>Ч</u></button><button type="button" data-command="insertUnorderedList">• Список</button><button type="button" data-command="insertOrderedList">1. Список</button></div><div class="wall-editor" data-wall-editor contenteditable="true" role="textbox" aria-multiline="true" aria-labelledby="wall-editor-label" data-placeholder="${user?.role==='admin'?'Напишите пост до 30000 символов':'Напишите пост от 1500 до 30000 символов'}"></div><div class="wall-compose-footer"><span data-count>0 / 30 000</span><label>Изображения (до двух, по 2 МБ) <input name="images" type="file" accept="image/jpeg,image/png,image/webp" multiple></label>${user?.role==='admin'?'':`<label class="wall-checkbox"><input name="needs_verdict" type="checkbox"> Требуется вердикт судьи</label>`}<button type="submit">Опубликовать${user?.role==='admin'?'':' · 3 ОП'}</button></div><p class="form-message" role="status"></p></form>`;
const renderComment=comment=>`<div class="wall-comment" data-comment="${Number(comment.id)}">${avatar(comment.avatar,comment.author)}<div><strong>${escape(comment.author)} · ${escape(comment.role==='admin'?'Администратор':comment.state||'Игрок')}</strong><small>${date(comment.created_at)}</small><p>${escape(comment.body)}</p><div class="wall-comment-reactions">${commentReactionButton('like',comment.likes,comment.my_reaction==='like')}${commentReactionButton('dislike',comment.dislikes,comment.my_reaction==='dislike')}</div>${comment.can_edit?'<button type="button" data-edit-comment>Редактировать</button>':''}</div></div>`;

export async function renderWall(host,user,onChange=()=>{},{topic:initialTopic=null,onTopic=()=>{}}={}){
  host.innerHTML='<p class="hint">Загружаю Стену…</p>';
  // Стена как форум: сначала темы, внутри темы — свёрнутые посты.
  let posts=[],hasMore=false,adminCatalog=null,topics=[],topic=initialTopic||null,requestVersion=0,postingEnabled=true;
  const filterPayload=()=>topic==='admin'?{filter:'admin'}:{filter:'state',state_key:topic};
  const currentTopic=()=>topics.find(item=>item.key===topic)||null;
  const topicSubtitle=()=>{const item=currentTopic();if(!item)return '';return item.post_count?`${Number(item.post_count)} ${plural(item.post_count,'пост','поста','постов')} · последний ${date(item.last_post_at)}`:'Постов пока нет';};
  // Писать можно только в свою тему: администратор — в «Администратор», игрок — в тему своего государства.
  const composeTopic=()=>user?.role==='admin'?'admin':(user?.role==='player'&&postingEnabled&&user?.state_ids?.length?`s:${Number(user.state_ids[0])}`:null);
  const composeHint=()=>{
    if(user?.role==='player'&&!postingEnabled)return 'Сейчас выкладывание постов выключено, ожидайте нового хода! Комментарии и вердикты по-прежнему доступны.';
    if(!user)return 'Войдите в аккаунт, чтобы публиковать посты.';
    if(user.role==='admin')return '';
    return 'Писать в этой теме может только её государство.';
  };
  const refresh=async(append=false)=>{
    const previousCount=posts.length, version=++requestVersion;
    const page=await wallApi('list',{...filterPayload(),offset:append?previousCount:0,limit:append?6:Math.max(6,previousCount+1),defer_media:true});if(!host.isConnected||version!==requestVersion)return;
    if(append){posts=[...posts,...page.slice(0,5)];hasMore=page.length>5;}
    else{posts=page.slice(0,Math.max(5,previousCount));hasMore=page.length>posts.length;}
    host.innerHTML=`<div class="wall-page"><div class="wall-layout"><div class="wall-side"><select class="wall-topic-select" aria-label="Тема Стены">${topics.map(item=>`<option value="${escape(item.key)}"${item.key===topic?' selected':''}>${escape(item.name)}</option>`).join('')}</select><nav class="wall-topic-nav" aria-label="Темы Стены">${topics.map(item=>`<button type="button" class="wall-topic${item.key===topic?' active':''}" data-topic="${escape(item.key)}"${item.key===topic?' aria-current="page"':''}><span class="wall-topic-name">${escape(item.name)}</span><span class="wall-topic-meta">${item.post_count?`${Number(item.post_count)} ${plural(item.post_count,'пост','поста','постов')} · ${date(item.last_post_at)}`:'Постов пока нет'}</span></button>`).join('')}</nav>${user?.role==='admin'?`<div class="wall-topic-admin"><button type="button" data-posting-toggle>${postingEnabled?'Запретить публикации игрокам':'Разрешить публикации игрокам'}</button><span class="form-message" data-posting-status role="status"></span></div>`:''}</div><div class="wall-main"><div class="wall-topic-head"><div><h2>${escape(currentTopic()?.name||'Администратор')}</h2><p class="hint">${escape(topicSubtitle())}</p></div></div>${topic===composeTopic()?composeMarkup(user):(composeHint()?`<p class="hint">${escape(composeHint())}</p>`:'')}<div class="wall-feed">${posts.map(post=>{const long=post.body.length>4000,brief=long?post.body.split(/\r?\n/)[0].slice(0,4000).trimEnd():post.body;return `<details class="application-panel wall-post" data-post="${Number(post.id)}">${postSummary(post)}<header class="wall-author">${avatar(post.avatar,post.author)}<div><strong>${escape(post.author)}</strong><small>${escape(post.role==='admin'?'Администратор':post.state||'Игрок')} · ${date(post.created_at)}</small></div>${post.needs_verdict&&!post.verdict?'<span class="badge">Ожидает вердикта</span>':''}${post.role!=='admin'&&post.judge?`<span class="wall-judge">${post.judge_is_admin?'Администратор':'Судья'}: <strong>${escape(post.judge)}</strong></span>`:''}<div class="wall-post-actions">${post.can_edit?'<button type="button" data-edit-post>Редактировать</button>':''}${user?.role==='admin'?'<button type="button" class="wall-delete" data-delete-post aria-label="Удалить пост">Удалить</button>':''}</div></header><div class="wall-images" data-wall-media></div><div class="wall-text wall-preview">${!long&&post.rich_body?renderWallDocument(post.rich_body):escape(brief)}${long?'…':''}</div>${long?`<div class="wall-text wall-full" hidden>${post.rich_body?renderWallDocument(post.rich_body):escape(post.body)}</div><button type="button" class="wall-expand" data-expand aria-expanded="false">Показать полностью</button>`:''}<div class="wall-reactions"><button type="button" data-reaction="like" class="${post.my_reaction==='like'?'active':''}">Нравится · ${Number(post.likes)}</button><button type="button" data-reaction="dislike" class="${post.my_reaction==='dislike'?'active':''}">Не нравится · ${Number(post.dislikes)}</button><span>Комментарии · ${post.comments.length}</span></div>${post.verdict?`<div class="wall-verdict"><strong>Вердикт · ${escape(post.verdict.state)}</strong><p>${escape(post.verdict.body)}</p>${post.verdict.treasury_expense||post.verdict.prestige_expense?`<small>Расходы: ${Number(post.verdict.treasury_expense)} G; ${Number(post.verdict.prestige_expense)} ОП</small>`:''}</div>`:''}<div class="wall-comments">${post.comments.map(renderComment).join('')}</div>${user?`<form class="wall-comment-form"><textarea name="body" maxlength="3000" required placeholder="Написать комментарий"></textarea><button type="submit">Отправить</button></form>`:`<p class="hint">Войдите в аккаунт, чтобы комментировать.</p>`}${post.can_verdict&&!post.verdict?`<details class="wall-verdict-editor" data-verdict-editor><summary>Вынести вердикт</summary><div data-verdict-form>Загружаю…</div></details>`:''}</details>`}).join('')||`<p class="hint">${topic===composeTopic()?'Постов пока нет — напишите первый.':'Постов пока нет.'}</p>`}</div>${hasMore?'<button type="button" data-wall-more>Показать следующие</button>':''}</div></div></div>`;
    const loadMedia=async card=>{
      const target=card.querySelector('[data-wall-media]');
      try{
        const media=await wallApi('media',{post_id:Number(card.dataset.post)});
        if(!card.isConnected||!media)return;
        card.dataset.mediaLoaded='1';
        target.innerHTML=(media.images||[]).map(src=>`<img src="${escape(src)}" alt="Изображение к посту" loading="lazy">`).join('');
        if(media.avatar)card.querySelector('.wall-author .wall-avatar')?.replaceWith(Object.assign(document.createElement('img'),{className:'wall-avatar',src:media.avatar,alt:''}));
        for(const comment of media.comments||[]){
          if(!comment.avatar)continue;
          card.querySelector(`[data-comment="${Number(comment.id)}"] .wall-avatar`)?.replaceWith(Object.assign(document.createElement('img'),{className:'wall-avatar',src:comment.avatar,alt:''}));
        }
      }catch(error){
        if(!card.isConnected)return;
        target.innerHTML='<button type="button">Не удалось загрузить изображения — повторить</button>';
        target.querySelector('button').onclick=()=>loadMedia(card);
      }
    };
    const cards=[...host.querySelectorAll('[data-post]')];
    // Открыт только один пост: раскрытие закрывает остальные и подгружает медиа.
    cards.forEach(card=>card.addEventListener('toggle',()=>{
      if(!card.open)return;
      for(const other of cards)if(other!==card&&other.open)other.open=false;
      if(!card.dataset.mediaLoaded)loadMedia(card);
    }));
    const compose=host.querySelector('.wall-compose');
    if(compose){const richEditor=setupWallEditor(compose);const toggle=host.querySelector("[data-compose-toggle]");toggle.onclick=()=>{compose.hidden=!compose.hidden;toggle.setAttribute("aria-expanded",String(!compose.hidden));if(!compose.hidden)richEditor.editor.focus();};compose.onsubmit=async event=>{event.preventDefault();const button=compose.querySelector('[type="submit"]');button.disabled=true;try{const files=[...compose.elements.images.files];if(files.length>2||files.some(file=>file.size>2*1024*1024||!['image/jpeg','image/png','image/webp'].includes(file.type)))throw Error('Допустимы два изображения JPG, PNG или WebP до 2 МБ каждое');const images=await Promise.all(files.map(file=>new Promise((resolve,reject)=>{const reader=new FileReader();reader.onload=()=>resolve(reader.result);reader.onerror=()=>reject(Error('Не удалось прочитать изображение'));reader.readAsDataURL(file);})));await wallApi('create',{title:compose.elements.title?.value||'',rich_body:richEditor.document(),images,needs_verdict:Boolean(compose.elements.needs_verdict?.checked)});posts=[];topics=await wallApi('filters').catch(()=>topics);onChange();await refresh();}catch(error){compose.querySelector('[role="status"]').textContent=error.message;button.disabled=false;}};}
    for(const card of host.querySelectorAll('[data-post]')){
      const postId=Number(card.dataset.post);
      const remove=card.querySelector('[data-delete-post]'); if(remove)remove.onclick=async()=>{if(!confirm('Удалить этот пост со Стены?'))return;remove.disabled=true;try{await wallApi('delete',{post_id:postId});posts=posts.filter(item=>Number(item.id)!==postId);onChange();await refresh();}catch(error){remove.disabled=false;remove.title=error.message;}}; const expand=card.querySelector('[data-expand]');if(expand)expand.onclick=()=>{const open=expand.getAttribute('aria-expanded')==='true';card.querySelector('.wall-preview').hidden=!open;card.querySelector('.wall-full').hidden=open;expand.setAttribute('aria-expanded',String(!open));expand.textContent=open?'Показать полностью':'Свернуть';};
      const post=posts.find(item=>Number(item.id)===postId);
      const editPost=card.querySelector('[data-edit-post]');if(editPost)editPost.onclick=()=>{const form=document.createElement('form');form.className='wall-compose stack';const toolbar=compose.querySelector('.wall-toolbar').cloneNode(true);form.append(toolbar);const editor=document.createElement('div');editor.className='wall-editor';editor.dataset.wallEditor='';editor.contentEditable='true';editor.setAttribute('role','textbox');editor.setAttribute('aria-label','Текст поста');editor.setAttribute('aria-multiline','true');editor.innerHTML=post.rich_body?renderWallDocument(post.rich_body):`<p>${escape(post.body).replace(/\n/g,'<br>')}</p>`;form.append(editor);const count=document.createElement('span');count.dataset.count='';form.append(count);const buttons=document.createElement('div');buttons.className='inline-actions';buttons.innerHTML='<button type="submit">Сохранить</button><button type="button" data-cancel>Отмена</button>';form.append(buttons);const message=document.createElement('p');message.className='form-message';message.setAttribute('role','status');form.append(message);card.querySelector('.wall-preview').before(form);card.querySelector('.wall-preview').hidden=true;const full=card.querySelector('.wall-full'),expand=card.querySelector('[data-expand]');if(full)full.hidden=true;if(expand)expand.hidden=true;editPost.disabled=true;const richEditor=setupWallEditor(form);form.querySelector('[data-cancel]').onclick=()=>{form.remove();card.querySelector('.wall-preview').hidden=false;if(expand)expand.hidden=false;editPost.disabled=false;};form.onsubmit=async event=>{event.preventDefault();const button=form.querySelector('[type="submit"]');button.disabled=true;try{await wallApi('edit_post',{post_id:postId,rich_body:richEditor.document()});await refresh();onChange();}catch(error){message.textContent=error.message;button.disabled=false;}};editor.focus();};
      card.querySelectorAll('[data-edit-comment]').forEach(button=>button.onclick=()=>{const row=button.closest('[data-comment]'),comment=post.comments.find(item=>Number(item.id)===Number(row.dataset.comment)),text=row.querySelector('p');const form=document.createElement('form');form.className='stack';const input=document.createElement('textarea');input.name='body';input.maxLength=3000;input.required=true;input.value=comment.body;form.append(input);const actions=document.createElement('div');actions.className='inline-actions';actions.innerHTML='<button type="submit">Сохранить</button><button type="button" data-cancel>Отмена</button>';form.append(actions);const message=document.createElement('p');message.className='form-message';message.setAttribute('role','status');form.append(message);text.hidden=true;button.hidden=true;text.after(form);form.querySelector('[data-cancel]').onclick=()=>{form.remove();text.hidden=false;button.hidden=false;};form.onsubmit=async event=>{event.preventDefault();const submit=form.querySelector('[type="submit"]');submit.disabled=true;try{await wallApi('edit_comment',{comment_id:Number(comment.id),body:input.value});await refresh();onChange();}catch(error){message.textContent=error.message;submit.disabled=false;}};input.focus();});
      const reactionButtons=[...card.querySelectorAll('[data-reaction]')];
      reactionButtons.forEach(button=>button.onclick=async()=>{
        reactionButtons.forEach(item=>item.disabled=true);
        try{
          const previous=post.my_reaction;
          const next=previous===button.dataset.reaction?null:button.dataset.reaction;
          await wallApi('react',{post_id:postId,reaction:button.dataset.reaction});
          if(previous==='like')post.likes=Math.max(0,Number(post.likes)-1);
          if(previous==='dislike')post.dislikes=Math.max(0,Number(post.dislikes)-1);
          if(next==='like')post.likes=Number(post.likes)+1;
          if(next==='dislike')post.dislikes=Number(post.dislikes)+1;
          post.my_reaction=next;
          reactionButtons.forEach(item=>{
            const reaction=item.dataset.reaction;
            item.classList.toggle('active',reaction===next);
            item.textContent=`${reaction==='like'?'Нравится':'Не нравится'} · ${Number(reaction==='like'?post.likes:post.dislikes)}`;
            item.removeAttribute('title');
          });
        }catch(error){button.title=error.message;}
        finally{reactionButtons.forEach(item=>item.disabled=false);}
      });
      const commentsHost=card.querySelector('.wall-comments');
      if(commentsHost)commentsHost.addEventListener('click',async event=>{
        const button=event.target.closest('[data-comment-reaction]');
        if(!button)return;
        const row=button.closest('[data-comment]');
        const reaction=button.dataset.commentReaction;
        const current=post.comments.find(item=>Number(item.id)===Number(row?.dataset.comment));
        if(!current)return;
        const previous=current.my_reaction||null,next=previous===reaction?null:reaction;
        const buttons=[...row.querySelectorAll('[data-comment-reaction]')];
        buttons.forEach(item=>item.disabled=true);
        try{
          await wallApi('react_comment',{comment_id:Number(current.id),reaction});
          if(previous==='like')current.likes=Math.max(0,Number(current.likes||0)-1);
          if(previous==='dislike')current.dislikes=Math.max(0,Number(current.dislikes||0)-1);
          if(next==='like')current.likes=Number(current.likes||0)+1;
          if(next==='dislike')current.dislikes=Number(current.dislikes||0)+1;
          current.my_reaction=next;
          buttons.forEach(item=>{
            const kind=item.dataset.commentReaction,active=kind===next;
            item.classList.toggle('active',active);
            item.setAttribute('aria-pressed',String(active));
            item.querySelector('[data-reaction-count]').textContent=Number(kind==='like'?current.likes:current.dislikes)||0;
          });
        }catch(error){button.title=error.message;}
        finally{buttons.forEach(item=>item.disabled=false);}
      });
      const comment=card.querySelector('.wall-comment-form');if(comment)comment.onsubmit=async event=>{
        event.preventDefault();
        const button=comment.querySelector('button'),body=comment.elements.body.value;
        button.disabled=true;
        try{
          const created=await wallApi('comment',{post_id:postId,body});
          let updated=null;
          try{
            const position=posts.findIndex(item=>Number(item.id)===postId);
            const page=await wallApi('list',{...filterPayload(),offset:position,limit:1});
            updated=page.find(item=>Number(item.id)===postId)||null;
          }catch{}
          if(updated){
            post.comments=updated.comments;
            card.querySelector('.wall-comments').innerHTML=post.comments.map(renderComment).join('');
          }else{
            const fallback={id:created.id,body,author:user.nickname,avatar:user.avatar_url||null,role:user.role,state:null,created_at:new Date().toISOString(),likes:0,dislikes:0,my_reaction:null};
            post.comments.push(fallback);
            card.querySelector('.wall-comments').insertAdjacentHTML('beforeend',renderComment(fallback));
          }
          card.querySelector('.wall-reactions span').textContent=`Комментарии · ${post.comments.length}`;
          comment.reset();
        }catch(error){
          comment.elements.body.setCustomValidity(error.message);
          comment.reportValidity();
          comment.elements.body.setCustomValidity('');
        }finally{button.disabled=false;}
      };
      const editor=card.querySelector('[data-verdict-editor]');
      if(editor)editor.ontoggle=async()=>{
        if(!editor.open||editor.dataset.ready)return;
        try{
          adminCatalog??=await adminModifiersApi('snapshot');
          const draft=await wallApi('get_verdict_draft',{post_id:postId});
          editor.dataset.ready='1';
          const states=adminCatalog.states||[],defs=adminCatalog.definitions||[];
          const targetStateId=Number(post.state_id);
          const targetState=states.find(item=>Number(item.id)===targetStateId)||null;
          const targetStateName=targetState?.name||post.state||'Государство не указано';
          const effectItems=[...modifierTypes(defs).map(d=>({value:String(d.index),label:`${d.effect} (${d.unit})`,group:d.group})),...resourceModifiers.map(d=>({value:d.id,label:d.label,group:'Ресурсы'})),...instantModifiers.map(d=>({value:d.id,label:d.label,group:'Разово'}))];
          const effectGroupOrder=[...MODIFIER_GROUP_ORDER,'Ресурсы','Разово'];
          const effectOptionsHtml=query=>{const search=query.trim().toLowerCase();const groups=new Map();for(const item of effectItems){if(search&&!item.label.toLowerCase().includes(search)&&!item.group.toLowerCase().includes(search))continue;if(!groups.has(item.group))groups.set(item.group,[]);groups.get(item.group).push(item);}return [...groups.entries()].sort((a,b)=>effectGroupOrder.indexOf(a[0])-effectGroupOrder.indexOf(b[0])).map(([group,items])=>`<optgroup label="${escape(group)}">${items.map(item=>`<option value="${escape(item.value)}">${escape(item.label)}</option>`).join('')}</optgroup>`).join('');};
          editor.querySelector('[data-verdict-form]').innerHTML=`<form class="wall-verdict-form"><p class="hint">Вердикт выносится государству, написавшему пост.</p><div class="wall-state-info" data-verdict-state-info></div><label>Текст вердикта <textarea name="body" maxlength="10000" required></textarea></label><label>Расход Казны, G <input name="treasury_expense" type="number" min="0" step="1" value="0"></label><label>Расход Престижа, ОП <input name="prestige_expense" type="number" min="0" step="1" value="0"></label><p class="hint" data-prestige-hint></p><div data-effect-rows></div><button type="button" data-add-effect>Добавить модификатор</button><div class="inline-actions"><button type="button" data-save-draft>Сохранить черновик</button><button type="submit">Опубликовать вердикт</button></div><p class="form-message" role="status"></p></form>`;
          const form=editor.querySelector('form');
          const status=form.querySelector('.form-message');
          const stateInfo=form.querySelector('[data-verdict-state-info]');
          stateInfo.innerHTML=`<article class="wall-state-card"><strong>${escape(targetStateName)}</strong><span>${escape(targetState?.form||'Форма правления не задана')}</span><span>Раса: ${escape(targetState?.race||'—')} · Религия: ${escape(targetState?.religion||'—')}</span><span>Казна Короны: ${Number(targetState?.treasury||0).toLocaleString('ru-RU')} G</span><span>Престиж: ${Number(targetState?.prestige||0).toLocaleString('ru-RU')} ОП</span></article>`;
          const prestigeHint=form.querySelector('[data-prestige-hint]');
          if(prestigeHint)prestigeHint.textContent=targetState?`Доступно Престижа: ${Number(targetState.prestige||0).toLocaleString('ru-RU')} ОП`:'';
          const addEffectRow=preset=>{
            const row=document.createElement('div');
            row.className='wall-effect-row';
            row.innerHTML=`<label>Поиск <input type="search" data-effect-search placeholder="Название модификатора"></label><label>Эффект <select name="definition_index">${effectOptionsHtml('')}</select></label><label data-scope-label>Область <select name="scope"><option value="state">Общая</option><option value="province">Конкретная провинция</option><option value="capital">Столичная провинция</option><option value="cities">Все города</option><option value="regions">Все регионы</option><option value="race">Конкретная раса</option><option value="religion">Конкретная религия</option><option value="marker">Конкретный порт</option></select></label><label data-scope-target hidden>Объект <select name="scope_target"></select></label><label>Значение <input name="value" type="number" step="any" required></label><label>Срок, ходов <input name="duration_turns" type="number" min="1" max="10000" step="1" placeholder="Постоянно"></label><button type="button">Убрать</button>`;
            const select=row.querySelector('[name="definition_index"]'),value=row.querySelector('[name="value"]'),scope=row.querySelector('[name="scope"]'),target=row.querySelector('[name="scope_target"]'),duration=row.querySelector('[name="duration_turns"]');
            const effectSearch=row.querySelector('[data-effect-search]');
            effectSearch.oninput=()=>{const previous=select.value;select.innerHTML=effectOptionsHtml(effectSearch.value);if([...select.options].some(option=>option.value===previous))select.value=previous;else if(select.options.length)select.value=select.options[0].value;if(select.options.length)select.onchange();};
            const syncScope=()=>{const def=defs[Number(select.value)],resource=isResourceModifier(select.value),port=def?.key==='port_upkeep',scoped=isInstantModifier(select.value)||['tax_efficiency','population_growth','population_growth_pp','race_assimilation_turns','religion_assimilation_turns','control_modifier_pp','development','production','recruit_growth','recruit_limit','trade_influence','garrison_hire_cost','garrison_upkeep','garrison_limit','garrison_limit_flat','militia_coefficient'].includes(def?.key);row.querySelector('[data-scope-label]').hidden=resource;[...scope.options].forEach(o=>o.hidden=port?!['state','marker'].includes(o.value):o.value==='marker'||(!scoped&&!(def?.key==='fortification_upkeep'?['state','province']:['state']).includes(o.value)));if(resource||scope.selectedOptions[0]?.hidden)scope.value='state';const needs=['province','race','religion','marker'].includes(scope.value);row.querySelector('[data-scope-target]').hidden=!needs;target.required=needs;if(needs){const previous=target.value;let rows=[];if(scope.value==='province')rows=(adminCatalog.provinces||[]).filter(p=>Number(p.state_id)===targetStateId);else if(scope.value==='marker')rows=(adminCatalog.ports||[]).filter(p=>Number(p.state_id)===targetStateId);else{const layer=scope.value==='race'?'races':'religions';rows=(adminCatalog.groups||[]).filter(g=>g.layer===layer&&Number(g.state_id)===targetStateId).filter((g,i,a)=>a.findIndex(x=>Number(x.id)===Number(g.id))===i);}target.innerHTML=rows.map(p=>`<option value="${Number(p.id)}">${escape(p.name)}</option>`).join('');if([...target.options].some(o=>o.value===previous))target.value=previous;}};
            select.onchange=()=>{const d=defs[Number(select.value)];value.value=d?(['%','п.п.'].includes(d.unit)?Number(d.value)*100:d.value):0;syncScope();};
            scope.onchange=syncScope;
            select.onchange();
            row.querySelector('button').onclick=()=>row.remove();
            if(preset&&typeof preset==='object'){
              if(preset.choice&&[...select.options].some(option=>option.value===String(preset.choice))){select.value=String(preset.choice);select.onchange();}
              if(preset.scope&&[...scope.options].some(option=>option.value===preset.scope)){scope.value=preset.scope;syncScope();}
              if(preset.target&&[...target.options].some(option=>option.value===String(preset.target)))target.value=String(preset.target);
              if(preset.value!==undefined&&preset.value!==null&&preset.value!=='')value.value=preset.value;
              if(preset.duration!==undefined&&preset.duration!==null&&preset.duration!=='')duration.value=preset.duration;
            }
            form.querySelector('[data-effect-rows]').append(row);
          };
          form.querySelector('[data-add-effect]').onclick=()=>addEffectRow();
          const collectDraftRows=()=>[...form.querySelectorAll('.wall-effect-row')].map(row=>({choice:row.querySelector('[name="definition_index"]').value,value:row.querySelector('[name="value"]').value,scope:row.querySelector('[name="scope"]').value,target:row.querySelector('[name="scope_target"]')?.value||'',duration:row.querySelector('[name="duration_turns"]').value}));
          if(draft){
            form.elements.body.value=draft.body||'';
            form.elements.treasury_expense.value=Number(draft.treasury_expense)||0;
            form.elements.prestige_expense.value=Number(draft.prestige_expense)||0;
            if(Array.isArray(draft.modifiers))for(const row of draft.modifiers)addEffectRow(row);
            status.textContent='Загружен сохранённый черновик.';
          }
          form.querySelector('[data-save-draft]').onclick=async()=>{
            const saveButton=form.querySelector('[data-save-draft]');saveButton.disabled=true;
            try{
              await wallApi('save_verdict_draft',{post_id:postId,body:form.elements.body.value,treasury_expense:Number(form.elements.treasury_expense.value)||0,prestige_expense:Number(form.elements.prestige_expense.value)||0,modifiers:collectDraftRows()});
              status.textContent='Черновик сохранён.';
            }catch(error){status.textContent=error.message;}
            finally{saveButton.disabled=false;}
          };
          form.onsubmit=async event=>{
            event.preventDefault();
            const button=form.querySelector('[type="submit"]');button.disabled=true;
            try{
              const modifiers=[...form.querySelectorAll('.wall-effect-row')].map(row=>{
                const choice=row.querySelector('[name="definition_index"]').value,i=Number(choice),d=defs[i],entered=Number(row.querySelector('[name="value"]').value),duration=row.querySelector('[name="duration_turns"]').value?Number(row.querySelector('[name="duration_turns"]').value):null;
                if(isResourceModifier(choice)){const resource=resourceModifierPayload(choice,entered);return {...resource,estate:'Корона',duration_turns:resource.timing==='once'?null:duration};}
                const scope=row.querySelector('[name="scope"]').value,target=Number(row.querySelector('[name="scope_target"]').value)||null;
                if(isInstantModifier(choice))return {instant_effect:choice.slice(8),value:entered,scope,province_id:scope==='province'?target:null,marker_id:scope==='marker'?target:null,group_id:['race','religion'].includes(scope)?target:null};
                return {definition_index:i,definition_key:d.key,value:['%','п.п.'].includes(d.unit)?entered/100:entered,duration_turns:duration,scope,province_id:scope==='province'?target:null,marker_id:scope==='marker'?target:null,group_id:['race','religion'].includes(scope)?target:null};
              });
              await wallApi('verdict',{post_id:postId,body:form.elements.body.value,treasury_expense:Number(form.elements.treasury_expense.value)||0,prestige_expense:Number(form.elements.prestige_expense.value)||0,modifiers});
              onChange();
              await refresh();
            }catch(error){status.textContent=error.message;button.disabled=false;}
          };
        }catch(error){editor.querySelector('[data-verdict-form]').textContent=error.message;}
      };
    }
    host.querySelectorAll('[data-topic]').forEach(button=>button.onclick=()=>{
      if(button.dataset.topic===topic)return;
      topic=button.dataset.topic;onTopic(topic);void refresh();
    });
    // На телефоне вместо ленты кнопок — выпадающий список тем.
    const topicSelect=host.querySelector('.wall-topic-select');
    if(topicSelect)topicSelect.onchange=()=>{if(topicSelect.value===topic)return;topic=topicSelect.value;onTopic(topic);void refresh();};
    const postingToggle=host.querySelector('[data-posting-toggle]');
    if(postingToggle)postingToggle.onclick=async()=>{postingToggle.disabled=true;try{const settings=await wallApi('set_posting',{enabled:!postingEnabled});postingEnabled=settings.player_posting_enabled;await refresh();}catch(error){host.querySelector('[data-posting-status]').textContent=error.message;postingToggle.disabled=false;}};
    const more=host.querySelector('[data-wall-more]');if(more)more.onclick=async()=>{more.disabled=true;try{await refresh(true);}catch(error){more.disabled=false;more.textContent='Ошибка загрузки — повторить';more.title=error.message;}};
  };
  const loadTopics=async()=>{
    host.innerHTML='<p class="hint">Загружаю Стену…</p>';
    try{
      const [filters,settings]=await Promise.all([wallApi('filters'),wallApi('settings')]);
      topics=Array.isArray(filters)?filters:[];postingEnabled=settings.player_posting_enabled;
      const hasTopic=value=>topics.some(item=>item.key===value);
      if(!topic||!hasTopic(topic))topic=hasTopic('admin')?'admin':(topics[0]?.key||'admin');
      await refresh();
    }catch(error){host.innerHTML=`<p class="form-message">Не удалось загрузить Стену: ${escape(error.message)}</p>`;}
  };
  await loadTopics();
}

