import 'dart:convert';
import 'dart:io';

import 'local_http_api.dart';

/// Small same-origin client; the user supplies the temporary token manually.
Map<String, LocalCampusWebAsset> localCampusWebAssets() {
  LocalCampusWebAsset asset(String mime, String text) => LocalCampusWebAsset(
    contentType: ContentType.parse('$mime; charset=utf-8'),
    bytes: utf8.encode(text),
  );
  return {
    '/': asset('text/html', _html),
    '/app.js': asset('application/javascript', _script),
    '/style.css': asset('text/css', _style),
  };
}

const _html = '''<!doctype html>
<html lang="zh-CN"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>本地校园数据</title><link rel="stylesheet" href="/style.css">
<script defer src="/app.js"></script></head><body>
<main><h1>本地校园数据</h1>
<p>在 App 的“本地校园接口”页面启动服务，并将页面上的临时令牌填在这里。数据只通过本机接口获取。</p>
<label for="token">访问令牌</label><input id="token" type="password" autocomplete="off" spellcheck="false">
<label for="path">查询接口</label><input id="path" value="/v1/timetable" spellcheck="false">
<p class="hint">例如 /v1/scores、/v1/courses、/v1/notices 或 /v1/classroom-options。带参数的接口请参考项目文档。</p>
<button id="read" type="button">读取数据</button><p id="status" role="status"></p>
<pre id="result" aria-label="查询结果"></pre>
<p class="hint">关闭 App 的接口页面后，本服务停止；请勿将令牌交给不信任的程序。</p>
</main></body></html>''';

const _script = ''''use strict';
const token = document.getElementById('token');
const path = document.getElementById('path');
const button = document.getElementById('read');
const status = document.getElementById('status');
const result = document.getElementById('result');
button.addEventListener('click', async () => {
  result.textContent = '';
  status.textContent = '';
  let url;
  try { url = new URL(path.value.trim(), location.origin); }
  catch (_) { status.textContent = '请输入有效的接口路径'; return; }
  if (url.origin !== location.origin || !url.pathname.startsWith('/v1/')) {
    status.textContent = '请输入本地校园接口路径'; return;
  }
  if (!token.value.trim()) { status.textContent = '请先输入访问令牌'; return; }
  button.disabled = true;
  status.textContent = '正在读取…';
  try {
    const response = await fetch(url, {headers: {'Authorization': 'Bearer ' + token.value.trim()}, cache: 'no-store'});
    const data = await response.json();
    status.textContent = response.ok ? '读取完成' : '读取失败（HTTP ' + response.status + '）';
    result.textContent = JSON.stringify(data, null, 2);
  } catch (_) { status.textContent = '无法连接本地接口，请检查 App 中的服务是否仍在运行'; }
  finally { button.disabled = false; }
});''';

const _style = '''
:root { color-scheme: light dark; font-family: system-ui, sans-serif; }
body { margin: 0; line-height: 1.5; }
main { max-width: 56rem; margin: 2rem auto; padding: 0 1.25rem; }
h1 { font-size: 1.5rem; }
label { display: block; font-weight: 600; margin-top: 1rem; }
input { box-sizing: border-box; width: 100%; padding: .7rem; font: inherit; }
button { padding: .7rem 1rem; font: inherit; cursor: pointer; }
pre { white-space: pre-wrap; overflow-wrap: anywhere; padding: 1rem; background: #80808020; border-radius: .5rem; }
.hint { opacity: .75; font-size: .9rem; }
''';
