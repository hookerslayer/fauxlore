import {readViewerCss} from './css-sources.mjs';
import {readUiSource, uiIncludes} from './ui-sources.mjs';
// Стена как форум: темы в левом меню (по умолчанию «Администратор»), внутри темы
// свёрнутые посты с названием. Тест держит связку миграции, снимка схемы,
// клиента, стилей и маршрутизации.
import fs from 'node:fs';
import assert from 'node:assert/strict';

const read = name => fs.readFileSync(new URL(`../${name}`, import.meta.url), 'utf8');
const migration = read('supabase/migrations/20261212190000_wall_forum.sql');
const schema = read('supabase/schema.sql');
const wall = read('wall.js');
const ui = readUiSource();
const css = readViewerCss();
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
assert.ok(migration.includes('order by q.is_admin desc,q.last_post_at desc nulls last,q.name'),
  'Темы не сортируются по активности с администратором первым');
assert.ok(/from fauxlore\.map_categories s left join fauxlore\.wall_posts p on p\.state_id=s\.id/.test(migration),
  'Темы не строятся по всем государствам (пустые темы потеряются)');

// 3. Темы живут в левом меню, отдельного экрана тем нет.
assert.ok(wall.includes('class="wall-topic-nav"'), 'Нет бокового меню с темами');
assert.ok(wall.includes('<div class="wall-layout">'), 'Нет двухколоночной раскладки Стены');
assert.ok(!wall.includes('const renderTopics=()=>'), 'Остался отдельный экран со списком тем');
assert.ok(!wall.includes('data-topics-back'), 'Осталась кнопка возврата к списку тем');
assert.ok(wall.includes("if(!topic||!hasTopic(topic))topic=hasTopic('admin')?'admin'"),
  'По умолчанию не открывается тема администратора');
assert.ok(wall.includes("if(button.dataset.topic===topic)return;"), 'Темы не переключаются из меню');
assert.ok(!wall.includes("filter==='all'"), 'Пустая лента ссылается на удалённую переменную filter');
assert.ok(wall.includes("topic===composeTopic()?'Постов пока нет — напишите первый.':'Постов пока нет.'"),
  'Пустая тема не показывает подсказку для первого поста');

// 4. Посты: аккордеон, название, судья, медиа по раскрытию.
assert.ok(/<details class="application-panel wall-post" data-post="\$\{Number\(post\.id\)\}">\$\{postSummary\(post\)\}/.test(wall),
  'Пост не свёрнут в раскрывающийся блок');
assert.ok(wall.includes('other.open=false'), 'Несколько постов могут быть раскрыты одновременно');
assert.ok(wall.includes('if(!card.dataset.mediaLoaded)loadMedia(card);'), 'Медиа не грузится при раскрытии поста');
assert.ok(/const postSummary=post=>/.test(wall) && wall.includes("String(post.title||'').trim()||"),
  'Свёрнутая карточка не показывает название с откатом на начало текста');
assert.ok(wall.includes('wall-judge">Судья: <strong>'), 'В свёрнутой карточке нет судьи');

// 5. Писать можно только в свою тему, название уходит в API.
assert.ok(/const composeTopic=\(\)=>user\?\.role==='admin'\?'admin'/.test(wall), 'Администратор не привязан к своей теме');
assert.ok(wall.includes('topic===composeTopic()?composeMarkup(user)'), 'Форма поста показывается в чужой теме');
assert.ok(wall.includes('name="title" maxlength="200"'), 'В форме поста нет названия');
assert.ok(wall.includes("title:compose.elements.title?.value||''"), 'Название не отправляется при публикации');
assert.ok(!wall.includes('Администратор пишет только'), 'Подсказка про тему администратора вернулась');
assert.ok(/composeHint\(\)\?`<p class="hint">/.test(wall), 'Пустая подсказка выводится как пустой абзац');

// 6. Маршрутизация: тема в адресе.
assert.ok(uiIncludes(ui, "if(section==='Стена')return `#view=${encodeURIComponent(section)}${topic?"),
  'Ссылка на тему не попадает в адрес');
assert.ok(uiIncludes(ui, "if(section==='Стена'){wallRouteTopic=params.get('topic')||null;}"),
  'Тема не восстанавливается из адреса');
assert.ok(uiIncludes(ui, '{topic:wallRouteTopic,onTopic:'), 'Карта не передаёт тему в Стену');

// 7. Стили: колонки, активная тема и плотные посты.
for (const selector of ['.wall-layout', '.wall-topic-nav', '.wall-topic.active', '.wall-topic-name',
  '.wall-post-summary', '.wall-post-title', '.wall-title-field']) {
  assert.ok(css.includes(selector), `Нет стилей ${selector}`);
}
assert.ok(/\.wall-feed\{display:grid;gap:8px\}/.test(css), 'Разрывы между постами не сокращены');
assert.ok(css.includes('.wall-feed>.wall-post+.wall-post{margin-top:0}'), 'Двойной отступ между постами не убран');
assert.ok(index.includes('viewer.js?v='), 'Версия клиента не обновлена');

// 8. Телефон: темы выбираются выпадающим списком, лента кнопок скрыта.
assert.ok(wall.includes('class="wall-topic-select"'), 'Нет выпадающего списка тем для телефона');
assert.ok(wall.includes("const topicSelect=host.querySelector('.wall-topic-select')"), 'Список тем не переключает тему');
assert.ok(wall.includes("wall-topic-select\" aria-label=\"Тема Стены\""), 'У списка тем нет доступного имени');
assert.ok(css.includes('.wall-topic-select{display:none}'), 'Список тем виден и на широком экране');
assert.ok(/\.wall-topic-nav\{display:none\}/.test(css), 'На телефоне остаётся лента кнопок');

console.log('PASS: Стена-форум: темы в меню, посты-аккордеоны и названия связаны');
