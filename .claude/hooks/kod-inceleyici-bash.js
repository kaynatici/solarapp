#!/usr/bin/env node
// kod-inceleyici ajanının PreToolUse hook'u: Bash'i yalnızca salt okunur git
// komutlarına izin verecek şekilde kısıtlar.
//
// Yalnızca .claude/agents/kod-inceleyici.md frontmatter'ından çağrılır; Claude Code
// bu hook'u sadece o ajan çalışırken etkinleştirir. Yine de ana oturumu veya başka
// bir ajanı asla engellememek için girdideki agent_type/agent_id ayrıca kontrol edilir.
//
// Çıkış kodları: 0 = izin ver, 2 = engelle (stderr ajana gerekçe olarak gösterilir).
//
// Denetim izin listesiyledir: kabuk özel karakterleri ve tırnaklar toptan reddedilir
// (tırnakla bölünmüş seçenekler, ör. --out''put=x, böylece imkânsızdır); `-` ile
// başlayan her kelime aşağıdaki listede olmalıdır (git'in seçenek kısaltmaları,
// ör. --outp, listede olmadığından reddedilir).

const AJAN = 'kod-inceleyici';
const IZINLI_ALT_KOMUTLAR = new Set(['status', 'diff', 'log', 'show', 'ls-files']);

// Kabuk zinciri, yönlendirme, alt kabuk, değişken, kaçış ve tırnak karakterleri
// (HEAD~1 ve HEAD^ gibi revizyonlar için ~ ve ^ serbesttir.)
const KABUK_KARAKTERI = /[;&|<>`$\\"'\n\r(){}*?[\]#]/;

const IZINLI_BAYRAK = new Set([
  '--', '--stat', '--shortstat', '--numstat', '--name-only', '--name-status', '--summary',
  '--cached', '--staged', '--merge-base', '--no-renames', '--find-renames', '--patch', '--no-patch',
  '--word-diff', '--ignore-all-space', '--ignore-space-at-eol', '--ignore-cr-at-eol', '--no-color',
  '--short', '--branch', '--porcelain', '--untracked-files', '--ignored',
  '--oneline', '--graph', '--decorate', '--abbrev-commit', '--follow', '--first-parent', '--reverse',
  '--others', '--exclude-standard', '--modified', '--deleted',
  '-p', '-s', '-b', '-u', '-w', '-M', '-o', '-m', '-d',
]);
// Değer alan seçenekler; değer yalnızca güvenli karakterlerden oluşur.
const IZINLI_DEGERLI = /^--(stat|unified|max-count|diff-filter|since|until|author|format|pretty|untracked-files|color|skip)=[\w.:%,@+-]+$/;
// -5, -n5, -U3
const IZINLI_SAYISAL = /^-(\d+|n\d+|U\d+)$/;

function engelle(neden) {
  process.stderr.write(
    `kod-inceleyici: komut engellendi (${neden}). Bash yalnızca salt okunur git komutları ` +
      `için kullanılabilir: git status, git diff, git log, git show, git ls-files; yaygın ` +
      `seçenekler (--stat, --cached, --name-only, --oneline, -n5, -- <yol> ...) izinli. ` +
      `Zincirleme (;, &&, |), yönlendirme (>, <), alt kabuk ve tırnak yok. Yolları ileri ` +
      `eğik çizgiyle yaz (lib/x.dart, lib\\x.dart değil). Dosya okumak için Read/Grep/Glob kullan.\n`,
  );
  process.exit(2);
}

function denetle(girdi) {
  const agentType = girdi.agent_type;
  const agentId = girdi.agent_id;
  // Ana oturum (agent bilgisi yok) veya başka bir ajan: hiçbir şeye karışma.
  if (agentType === undefined && agentId === undefined) return;
  if (agentType !== undefined && agentType !== AJAN) return;
  // Buradan sonrası kod-inceleyici (ya da agent_type taşımayan, yalnızca bu
  // ajanın frontmatter'ında kayıtlı olduğumuz bir subagent çağrısı).

  if (girdi.tool_name !== 'Bash') engelle(`${girdi.tool_name} aracı kullanılamaz`);

  const komut = String(girdi.tool_input?.command ?? '').trim();
  if (komut === '') engelle('boş komut');
  const ozel = komut.match(KABUK_KARAKTERI);
  if (ozel) engelle(`izin verilmeyen karakter: ${JSON.stringify(ozel[0])}`);

  const k = komut.split(/\s+/);
  if (k[0] !== 'git') engelle(`"${k[0]}" komutu`);
  if (!IZINLI_ALT_KOMUTLAR.has(k[1])) engelle(`"git ${k[1] ?? ''}" izinli değil`);

  let yollar = false; // `--` sonrası her şey yoldur
  for (const a of k.slice(2)) {
    if (yollar || !a.startsWith('-')) continue;
    if (a === '--') {
      yollar = true;
      continue;
    }
    if (!IZINLI_BAYRAK.has(a) && !IZINLI_DEGERLI.test(a) && !IZINLI_SAYISAL.test(a)) {
      engelle(`"${a}" seçeneği izin listesinde değil`);
    }
  }
}

let veri = '';
process.stdin.setEncoding('utf8');
process.stdin.on('data', (p) => (veri += p));
process.stdin.on('end', () => {
  let girdi;
  try {
    girdi = JSON.parse(veri);
  } catch {
    // Girdi okunamıyorsa güvenli tarafta kal: bu hook yalnızca kod-inceleyici
    // çalışırken kayıtlıdır, engellemek ana oturumu etkilemez.
    engelle('hook girdisi okunamadı');
  }
  denetle(girdi);
  process.exit(0);
});
