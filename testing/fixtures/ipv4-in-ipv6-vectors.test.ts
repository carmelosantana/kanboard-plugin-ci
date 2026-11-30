// Checks the shared IPv4-in-IPv6 vectors against an independent decoder, so a vector's declared readings and class
// are what its bytes say. Plugins' URL-guard tests consume the dataset; this keeps it honest.
// Run: node --test testing/fixtures/ipv4-in-ipv6-vectors.test.ts
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { isIPv6 } from 'node:net';

type Vector = { addr: string; family: string; ipv4: string[]; class: string };
const data = JSON.parse(readFileSync(new URL('./ipv4-in-ipv6-vectors.json', import.meta.url), 'utf8')) as {
  vectors: Vector[];
};

/** The 16 bytes of an IPv6 literal (with "::" and an optional dotted-quad tail). */
function bytes(addr: string): number[] {
  let text = addr.toLowerCase();
  const quad = text.match(/(\d+)\.(\d+)\.(\d+)\.(\d+)$/);
  if (quad) {
    const [a, b, c, d] = quad.slice(1).map(Number);
    text = text.slice(0, quad.index) + ((a << 8) | b).toString(16) + ':' + ((c << 8) | d).toString(16);
  }
  const [head, tail] = text.includes('::') ? text.split('::') : [text, undefined];
  const h = head ? head.split(':') : [];
  const t = tail ? tail.split(':') : [];
  const groups = tail === undefined ? h : [...h, ...Array(8 - h.length - t.length).fill('0'), ...t];
  assert.equal(groups.length, 8, `${addr}: 8 groups`);
  return groups.flatMap((g) => [parseInt(g, 16) >> 8, parseInt(g, 16) & 255]);
}

const v4 = (b: number[]) => b.join('.');
const zero = (b: number[]) => b.every((x) => x === 0);

/** RFC 6052 §2.2: the IPv4 octets for a /bits prefix, skipping the reserved u octet (byte 8). */
function nat64(b: number[], bits: number): number[] {
  const tail = [...b.slice(0, 8), ...b.slice(9)];
  const start = bits / 8 - (bits > 64 ? 1 : 0);
  return tail.slice(start, start + 4);
}

function readings(v: Vector): string[] {
  const b = bytes(v.addr);
  const local = v.family.match(/^nat64-local\/(\d+)$/);
  if (local) {
    assert.deepEqual(b.slice(0, 6), [0, 0x64, 0xff, 0x9b, 0, 1], `${v.addr}: in 64:ff9b:1::/48`);
    return [v4(nat64(b, Number(local[1])))];
  }
  switch (v.family) {
    case 'mapped':
      assert.ok(zero(b.slice(0, 10)) && b[10] === 255 && b[11] === 255, `${v.addr}: ::ffff:0:0/96`);
      return [v4(b.slice(12))];
    case 'siit':
      assert.ok(zero(b.slice(0, 8)) && b[8] === 255 && b[9] === 255 && zero(b.slice(10, 12)), `${v.addr}: ::ffff:0:0:0/96`);
      return [v4(b.slice(12))];
    case 'compat':
      assert.ok(zero(b.slice(0, 12)), `${v.addr}: ::/96`);
      return [v4(b.slice(12))];
    case '6to4':
      assert.deepEqual(b.slice(0, 2), [0x20, 0x02], `${v.addr}: 2002::/16`);
      return [v4(b.slice(2, 6))];
    case 'teredo':
      assert.deepEqual(b.slice(0, 4), [0x20, 0x01, 0, 0], `${v.addr}: 2001::/32`);
      return [v4(b.slice(4, 8)), v4(b.slice(12).map((x) => x ^ 255))];
    case 'nat64-wkp':
      assert.ok(b[1] === 0x64 && b[2] === 0xff && b[3] === 0x9b && b[0] === 0 && zero(b.slice(4, 12)), `${v.addr}: 64:ff9b::/96`);
      return [v4(b.slice(12))];
  }
  throw new Error(`${v.addr}: unknown family ${v.family}`);
}

const CLASSES: [string, number, string[]][] = [
  ['metadata', 3, ['169.254.169.254/32', '100.100.100.200/32']],
  ['link-local', 3, ['169.254.0.0/16']],
  ['unspecified', 3, ['0.0.0.0/8']],
  ['loopback', 2, ['127.0.0.0/8']],
  ['private', 2, ['10.0.0.0/8', '172.16.0.0/12', '192.168.0.0/16']],
  ['cgnat', 2, ['100.64.0.0/10']],
  ['benchmark', 2, ['198.18.0.0/15']],
];
const num = (ip: string) => ip.split('.').reduce((n, o) => n * 256 + Number(o), 0);
function classOf(ip: string): [string, number] {
  for (const [name, rank, cidrs] of CLASSES) {
    for (const cidr of cidrs) {
      const [net, bits] = cidr.split('/');
      const size = 2 ** (32 - Number(bits));
      if (Math.floor(num(ip) / size) === Math.floor(num(net) / size)) return [name, rank];
    }
  }
  return ['public', 0];
}

test('the dataset is non-trivial and every address is unique', () => {
  assert.ok(data.vectors.length >= 30);
  const families = new Set(data.vectors.map((v) => v.family.split('/')[0]));
  for (const f of ['mapped', 'siit', 'compat', '6to4', 'teredo', 'nat64-wkp', 'nat64-local']) assert.ok(families.has(f), f);
  assert.equal(new Set(data.vectors.map((v) => v.addr)).size, data.vectors.length);
});

for (const v of data.vectors) {
  test(`${v.addr} (${v.family}) carries ${v.ipv4.join(', ')}: ${v.class}`, () => {
    assert.ok(isIPv6(v.addr), 'a valid IPv6 literal');
    assert.deepEqual(readings(v), v.ipv4);
    const strictest = v.ipv4.map(classOf).sort((a, b) => b[1] - a[1])[0];
    assert.notEqual(strictest[0], 'public', 'carries a non-public IPv4');
    assert.equal(strictest[0], v.class);
  });
}
