// Стена как форум: темы (Администратор первым, дальше по активности), внутри темы
// свёрнутые посты с названием. Тест держит связку миграции, снимка схемы,
// клиента и маршрутизации, чтобы части не разъехались.
import fs from 'node:fs';
import assert from 'node:assert/strict';

const read = name => fs.readFileSync(new URL(`../${name}`, import.meta.url), 'utf8');
const migration = read('supabase/migrations/20261212190000_wall_forum.sql');
const schema = read('supabase/schema.sql');
const wall = read('wall.js');
const ui = read('ui.js');
const css = read('viewer.css');
const index = read('vps/production-index.html');

// 1. Схема: название поста с ограничением длины.
assert.ok(/alter table fauxlore\.wall_posts add column if not exists title text;/.test(migration),
  'Миграция не добавляет колонку названия');
assert.ok(/wall_posts_title_check[\s\S]{0,120}length\(btrim\(title\)\) between 1 and 200/.test(migration),
  'Миграция не ограничивает длину названия');
assert.ok(schema.includes('title text,') && schema.includes('wall_posts_title_check'),
  'Снимок схемы не содержит названия поста');

// 2. API: название в create/edit_post/list и темы в filters.
assert.ok(migration.includes('needs_verdict,title) values('), 'Создание поста не сохраняет название');
assert.ok(migration.includes("title=case when payload ? 'title' then title_value else title end"),
  'Редактирование поста не меняет название');
assert.ok(migration.includes("'title',p.title"), 'Список постов не отдаёт название');
assert.ok(migration.includes("'post_count',q.post_count,'last_post_at',q.last_post_at"),
  'Темы не отдают число постов и время последнего');
assert.ok(migration.includes("order by q.is_admin desc,q.last_post_at desc nulls last,q.name"),
  'Темы не сортируются по активности с администратором первым');
assert.ok(/from fauxlore\.map_categories s left join fauxlore\.wall_posts p on p\.state_id=s\.id/.test(migration),
  'Темы не строятся по всем государствам (пустые темы потеряются)');

// 3. Клиент: темы, аккордеон, название.
assert.ok(wall.includes('const renderTopics=()=>'), 'Нет экрана тем');
assert.ok(wall.includes('class="wall-topic" data-topic='), 'Темы не кликабельны');
assert.ok(wall.includes("class=\"wall-topic-meta\""), 'У темы нет подписи с количеством и датой');
assert.ok(/<details class="application-panel wall-post" data-post="\$\{Number\(post\.id\)\}">\$\{postSummary\(post\)\}/.test(wall),
  'Пост не свёрнут в раскрывающийся блок');
assert.ok(wall.includes('other.open=false'), 'Несколько постов могут быть раскрыты одновременно');
assert.ok(wall.includes('if(!card.dataset.mediaLoaded)loadMedia(card);'), 'Медиа не грузится при раскрытии поста');
assert.ok(/const postSummary=post=>/.test(wall) && wall.includes("String(post.title||'').trim()||"),
  'Свёрнутая карточка не показывает название с откатом на начало текста');
assert.ok(wall.includes('wall-judge">Судья: <strong>'), 'В свёрнутой карточке нет судьи');
assert.ok(wall.includes('data-topics-back'), 'Нет возврата к списку тем');

// 4. Писать можно только в свою тему, название уходит в API.
assert.ok(/const composeTopic=\(\)=>user\?\.role==='admin'\?'admin'/.test(wall), 'Администратор не привязан к своей теме');
assert.ok(wall.includes('topic===composeTopic()?composeMarkup(user)'), 'Форма поста показывается в чужой теме');
assert.ok(wall.includes('name="title" maxlength="200"'), 'В форме поста нет названия');
assert.ok(wall.includes("title:compose.elements.title?.value||''"), 'Название не отправляется при публикации');

// 5. Маршрутизация: тема в адресе.
assert.ok(ui.includes("if(section==='Стена')return `#view=${encodeURIComponent(section)}${topic?"),
  'Ссылка на тему не попадает в адрес');
assert.ok(ui.includes("if(section==='Стена'){wallRouteTopic=params.get('topic')||null;}"),
  'Тема не восстанавливается из адреса');
assert.ok(ui.includes("renderWall(content,user,") && ui.includes('{topic:wallRouteTopic,onTopic:'),
  'Карта не передаёт тему в Стену');
assert.ok(ui.includes('wallRouteTopic=null;renderMenu(view===\'wall\''), 'Кнопка «Стена» не сбрасывает тему');

// 6. Стили и сборка.
for (const selector of ['.wall-topics', '.wall-topic-name', '.wall-post-summary', '.wall-post-title', '.wall-title-field']) {
  assert.ok(css.includes(selector), `Нет стилей ${selector}`);
}
assert.ok(index.includes('viewer.js?v='), 'Версия клиента не обновлена');

console.log('PASS: Стена-форум: темы, посты-аккордеоны и названия связаны');
