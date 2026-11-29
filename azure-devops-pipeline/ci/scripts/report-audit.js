#!/usr/bin/env node
/*
 * Summarises the text output of `npm audit` for the pipeline log.
 *
 * Why a script instead of a shell one-liner: npm changed the shape (and later
 * added --json) of `npm audit` output several times. Counting the severity
 * words in the human readable report works on npm 6 (what Node 10 ships) and
 * on npm 10+. The script always exits 0 so it can never break a build;
 * the pipeline decides whether the audit step is allowed to fail.
 *
 * Usage: node ci/scripts/report-audit.js <path-to-npm-audit-output>
 */
'use strict';

const fs = require('fs');

const file = process.argv[2];
let text = '';

try {
  text = fs.readFileSync(file, 'utf8');
} catch (err) {
  console.log('npm audit output could not be read (' + err.message + ') - skipping summary.');
  process.exit(0);
}

function countWord(word) {
  const re = new RegExp('\\b' + word + '\\b', 'gi');
  const hits = text.match(re);
  return hits ? hits.length : 0;
}

// "Find 5 vulnerabilities (3 low, 1 moderate, 1 high)" style totals (npm 6/7/8/10).
const totalMatch = text.match(/(\d+)\s+vulnerabilit(?:y|ies)/i);
const totals = {
  critical: countWord('critical'),
  high: countWord('high\s+severity'),
  moderate: countWord('moderate'),
  low: countWord('low\s+severity')
};

const reported = totalMatch ? totalMatch[1] : 'unknown';
/* The severity words also appear in the legend, so treat the numbers as a
 * rough indicator rather than an exact count - the raw report is printed
 * above this summary in the same log. */
console.log('');
console.log('=== npm audit summary =========================================');
console.log('Vulnerabilities reported : ' + reported);
console.log('Mentions of critical     : ' + totals.critical);
console.log('Mentions of high         : ' + totals.high);
console.log('Mentions of moderate     : ' + totals.moderate);
console.log('Mentions of low          : ' + totals.low);
console.log('(The full npm audit report is printed above in this log.)');
console.log('================================================================');

const highOrCritical = totals.critical + totals.high;
if (highOrCritical > 0) {
  console.log(
    '##vso[task.logissue type=warning]npm audit reported potential high/critical advisories (' +
      highOrCritical +
      ' mention(s)). Track them and plan the dependency upgrade.'
  );
}
