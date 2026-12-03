#!/usr/bin/env bash
# Online integration smoke test for danbooru-tag-mcp.
#
# Runs the real binary over stdio and calls every MCP tool against the
# live Danbooru API (anonymous), asserting response shapes — including a
# tagger-era name whose wd14 verdict must ride the not-found error. This is
# the canary for upstream API drift: when /related_tag.json was revamped in
# 2024 the fixture-based unit tests stayed green — only a live call catches
# that.
#
# Isolation: DANBOORU_MCP_NO_BOOTSTRAP=1 is exported below, so the test
# binary never writes the user PATH or registry during the MCP smoke (even
# when a release-flavored exe is passed in). Every call hits the live
# Danbooru API structurally: the response cache was removed in 0.7.0, so
# there is nothing to serve from but the network — this is the upstream-drift
# canary. Files written: a temp output file and a repo-local guard temp dir,
# both removed on exit; nothing outside the repo is modified (the one
# deliberate exception is documented in the bootstrap guard paragraph).
#
# Bootstrap guard section: after the MCP assertions the script runs
# "go run . version" with DANBOORU_MCP_NO_BOOTSTRAP emptied per command (the
# one place the isolation export above is lifted) - twice on the default
# cache (a cold run executes from Temp, a hot run from the go-build cache)
# and twice with GOENV pointing at a temp env file that sets a custom GOCACHE
# outside Temp - then asserts the raw registry user PATH gained no go-build
# entry. A guard REGRESSION writes the ephemeral path into the real user PATH
# before the assertion fires: back up your user PATH before running locally;
# the CI runner is disposable. This section needs the Go toolchain, cygpath
# and powershell (Git Bash on Windows).
#
# Usage:
#   bash scripts/integration-test.sh [exe]
#   Default exe: dist/amd64/danbooru-tag-mcp.exe (build it first: make build).
#   stdin hold-open time is tunable via DANBOORU_MCP_IT_SLEEP (default 120s:
#   the multi-tag scans cost several requests each).

set -euo pipefail

EXE="${1:-dist/amd64/danbooru-tag-mcp.exe}"
SLEEP="${DANBOORU_MCP_IT_SLEEP:-120}"

if [ ! -f "$EXE" ]; then
  echo "[integration] exe not found: $EXE (build it first: make build)" >&2
  exit 1
fi
if ! command -v python >/dev/null 2>&1; then
  echo "[integration] python is required for the JSON assertions" >&2
  exit 1
fi

# Hard isolation: never touch the machine PATH/registry, whatever the flavor
# of the binary under test. The live-upstream guarantee needs no flag: the
# response cache was removed in 0.7.0, so every call must reach the network.
export DANBOORU_MCP_NO_BOOTSTRAP=1

# Anonymous by force: a shell that sourced the local .env for a credentialed
# test must not turn the online smoke into a logged-in run (other limits,
# other answers).
unset DANBOORU_LOGIN DANBOORU_API_KEY

OUT="$(mktemp)"
trap 'rm -f "$OUT"' EXIT

echo "[integration] exe: $EXE (holding stdin open ${SLEEP}s for 31 requests)"

req() { printf '%s\n' "$1"; }

{
  req '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2024-11-05","capabilities":{},"clientInfo":{"name":"integration","version":"0.0.1"}}}'
  req '{"jsonrpc":"2.0","method":"notifications/initialized"}'
  req '{"jsonrpc":"2.0","id":2,"method":"tools/list","params":{}}'
  req '{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"search_tags","arguments":{"query":"blue_hair","limit":3}}}'
  req '{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"get_tag_info","arguments":{"name":"blue_hair"}}}'
  req '{"jsonrpc":"2.0","id":5,"method":"tools/call","params":{"name":"get_related_tags","arguments":{"tag":"blue_hair","limit":3}}}'
  req '{"jsonrpc":"2.0","id":6,"method":"tools/call","params":{"name":"get_tag_alias","arguments":{"name":"sailor_suit"}}}'
  req '{"jsonrpc":"2.0","id":7,"method":"tools/call","params":{"name":"get_tag_wiki","arguments":{"title":"firefly_(honkai:_star_rail)","include_description":true}}}'
  req '{"jsonrpc":"2.0","id":8,"method":"tools/call","params":{"name":"search_posts","arguments":{"tags":"1girl rating:e","limit":2}}}'
  req '{"jsonrpc":"2.0","id":9,"method":"tools/call","params":{"name":"search_posts","arguments":{"tags":"1girl blue_hair long_hair"}}}'
  req '{"jsonrpc":"2.0","id":10,"method":"tools/call","params":{"name":"get_tag_info","arguments":{"name":"gold_footwear"}}}'
  req '{"jsonrpc":"2.0","id":11,"method":"tools/call","params":{"name":"search_tags","arguments":{"query":"gold footwear","limit":5}}}'
  req '{"jsonrpc":"2.0","id":12,"method":"tools/call","params":{"name":"get_tag_profile","arguments":{"tag":"arm_up","sample":200}}}'
  req '{"jsonrpc":"2.0","id":13,"method":"tools/call","params":{"name":"get_tags_info","arguments":{"names":["blue_hair","gold_footwear","not_a_real_tag_xyz"]}}}'
  req '{"jsonrpc":"2.0","id":14,"method":"tools/call","params":{"name":"get_tag_profile","arguments":{"tag":"arm_up","with":"holding_weapon","sample":50}}}'
  req '{"jsonrpc":"2.0","id":15,"method":"tools/call","params":{"name":"get_tag_profile","arguments":{"tag":"arm_up","rating":"g","sample":20}}}'
  req '{"jsonrpc":"2.0","id":16,"method":"tools/call","params":{"name":"search_tags","arguments":{"query":"firefly","category":"character","limit":5}}}'
  req '{"jsonrpc":"2.0","id":17,"method":"tools/call","params":{"name":"get_tag_info","arguments":{"name":"sailor_suit"}}}'
  req '{"jsonrpc":"2.0","id":18,"method":"tools/call","params":{"name":"search_posts","arguments":{"tags":"1girl","limit":21}}}'
  req '{"jsonrpc":"2.0","id":19,"method":"tools/call","params":{"name":"get_tag_profile","arguments":{"tag":"firefly_(honkai:_star_rail)","sample":20}}}'
  req '{"jsonrpc":"2.0","id":20,"method":"tools/call","params":{"name":"get_tag_profile","arguments":{"tag":"firefly_(honkai:_star_rail)","with":"honkai:_star_rail","sample":20}}}'
  req '{"jsonrpc":"2.0","id":21,"method":"tools/call","params":{"name":"get_tag_profile","arguments":{"tag":"character:firefly_(honkai:_star_rail)","sample":20}}}'
  req '{"jsonrpc":"2.0","id":22,"method":"tools/call","params":{"name":"search_posts","arguments":{"tags":"blue hair"}}}'
  req '{"jsonrpc":"2.0","id":23,"method":"tools/call","params":{"name":"search_posts","arguments":{"tags":"blue hair order:random"}}}'
  req '{"jsonrpc":"2.0","id":24,"method":"tools/call","params":{"name":"search_posts","arguments":{"tags":"blue xyzzy"}}}'
  req '{"jsonrpc":"2.0","id":25,"method":"tools/call","params":{"name":"search_posts","arguments":{"tags":"blue_hair","count_only":true}}}'
  req '{"jsonrpc":"2.0","id":26,"method":"tools/call","params":{"name":"get_related_tags","arguments":{"tag":"arm_up","limit":10}}}'
  req '{"jsonrpc":"2.0","id":27,"method":"tools/call","params":{"name":"search_posts","arguments":{"tags":"1girl arm_up sword","limit":10}}}'
  req '{"jsonrpc":"2.0","id":28,"method":"tools/call","params":{"name":"search_posts","arguments":{"tags":"1girl arm_up sword order:score","limit":3}}}'
  req '{"jsonrpc":"2.0","id":29,"method":"tools/call","params":{"name":"search_posts","arguments":{"tags":"firefly_(honkai:_star_rail) honkai:_star_rail 1girl","limit":5}}}'
  req '{"jsonrpc":"2.0","id":30,"method":"tools/call","params":{"name":"search_posts","arguments":{"tags":"1girl arm_up sword","count_only":true}}}'
  req '{"jsonrpc":"2.0","id":31,"method":"tools/call","params":{"name":"search_posts","arguments":{"tags":"blue hair one two three four five","limit":3}}}'
  sleep "$SLEEP"
} | "$EXE" > "$OUT"

echo "[integration] asserting responses..."
python - "$OUT" <<'PYEOF'
import json
import sys

resp = {}
with open(sys.argv[1], encoding='utf-8') as fh:
    for line in fh:
        line = line.strip()
        if line:
            msg = json.loads(line)
            if msg.get('id') is not None:
                resp[msg['id']] = msg

failures = []

def check(cond, label):
    print(('  ok   ' if cond else '  FAIL ') + label)
    if not cond:
        failures.append(label)

def payload(rid):
    msg = resp.get(rid)
    if msg is None:
        failures.append('id %d: no response' % rid)
        return {}
    if 'error' in msg:
        failures.append('id %d: jsonrpc error %s' % (rid, msg['error']))
        return {}
    content = msg.get('result', {}).get('content')
    if not content:
        failures.append('id %d: empty content' % rid)
        return {}
    return json.loads(content[0]['text'])

# 1. initialize handshake
info = resp.get(1, {}).get('result', {}).get('serverInfo', {})
check(info.get('name') == 'danbooru-tags', 'initialize: server reports danbooru-tags')

# 2. all eight tools registered
tools_listed = resp.get(2, {}).get('result', {}).get('tools', [])
names = sorted(t['name'] for t in tools_listed)
expected = sorted(['search_tags', 'get_tag_info', 'get_tags_info',
                   'get_related_tags', 'get_tag_alias', 'get_tag_wiki',
                   'search_posts', 'get_tag_profile'])
check(names == expected, 'tools/list: exactly the eight tools')

# 2b. anti-regression (the 0.7.0 cache removal): no tool may offer the old
#     refresh parameter again — if the cache ever comes back it must not
#     silently re-add per-call bypass flags.
refreshed = [t['name'] for t in tools_listed
             if 'refresh' in (t.get('inputSchema') or {}).get('properties', {})]
check(not refreshed, 'tools/list: no tool exposes a refresh parameter%s'
      % (' (found on %s)' % refreshed if refreshed else ''))

# 2c. anti-regression (PRD R2): no response text may carry the old
#     stale-cache markers, at any depth (the serialized JSON key patterns,
#     so prose mentions cannot false-positive).
def carries_marker(msg):
    for c in (msg.get('result', {}) or {}).get('content') or []:
        text = c.get('text') if isinstance(c, dict) else None
        if isinstance(text, str) and ('"stale":' in text or '"cached_at":' in text):
            return True
    return False

marker_ids = sorted(rid for rid, msg in resp.items() if carries_marker(msg))
check(not marker_ids, 'no response carries stale/cached_at cache markers%s'
      % (' (ids %s)' % marker_ids if marker_ids else ''))

# 3. search_tags
tags = payload(3).get('tags')
check(bool(tags) and tags[0].get('post_count', 0) > 0,
      'search_tags: results carry name + post_count')

# 4. get_tag_info
tag = payload(4)
check(tag.get('name') == 'blue_hair' and tag.get('post_count', 0) > 0,
      'get_tag_info: exact tag lookup')

# 5. get_related_tags: the upstream drift canary (broken by the 2024 revamp)
related = payload(5).get('related')
check(bool(related) and bool(related[0].get('tag'))
      and isinstance(related[0].get('similarity'), float)
      and all(e.get('category') != 5 for e in related),
      'get_related_tags: entries carry tag + similarity, meta tags excluded')

# 6. get_tag_alias
alias = payload(6).get('alias')
check(bool(alias) and alias.get('consequent') == 'sailor',
      'get_tag_alias: sailor_suit resolves to sailor')

# 7. get_tag_wiki: structured fields replace the raw body. The firefly page
#    must distill into summary/intro_tags/rules/see_also/example_posts, keep
#    linked_tags, expose the appearance prose only via include_description,
#    and never carry a body key.
# The "or [{}]" keeps an upstream outage survivable: every page7 check below
# then FAILs cleanly instead of crashing the whole assertion run on None[0].
page7 = (payload(7).get('wiki_pages') or [{}])[0]
check(bool(page7.get('summary')) and 'Honkai: Star Rail' in page7['summary'],
      'get_tag_wiki: summary distilled from the intro')
check(len(page7.get('intro_tags', [])) >= 20
      and 'grey hair' in page7['intro_tags'],
      'get_tag_wiki: intro_tags carry the appearance tag targets')
check('body' not in page7, 'get_tag_wiki: raw body absent')
check(bool(page7.get('description'))
      and 'grey hair' in page7['description']
      and '[[[' not in page7['description'],
      'get_tag_wiki: include_description returns the flattened intro prose')
check(len(page7.get('example_posts', [])) > 0
      and all(isinstance(i, int) for i in page7['example_posts']),
      'get_tag_wiki: example post ids extracted')
check(len(page7.get('linked_tags', [])) > 0,
      'get_tag_wiki: linked_tags union still present')

# 8. search_posts honors the caller's rating metatag + per-post categorized
#    tag list. (No default rating is injected — that boundary is pinned
#    deterministically by TestSearchPosts_NoRatingInjection at the mock layer.)
posts = payload(8).get('posts')
check(bool(posts) and all(p.get('rating') == 'e' for p in posts)
      and all(isinstance(p.get('tags', {}).get('general'), list)
              and len(p['tags']['general']) > 0 for p in posts),
      'search_posts: caller rating metatag honored + categorized tag list per post')
# Every posts request asks Danbooru for the light field set, so pin that the
# consumed fields still arrive: the id/number/url fields and all five tag
# categories of every post.
check(bool(posts) and all(k in p for p in posts for k in
                          ('id', 'rating', 'score', 'fav_count', 'preview_file_url', 'large_file_url'))
      and all(set(p.get('tags', {})) == {'copyright', 'artist', 'character', 'general', 'meta'}
              for p in posts),
      'search_posts: light post payload still carries every consumed field')

def tagset(post):
    return set(t for group in (post.get('tags') or {}).values() for t in group)

# 9. search_posts with three content tags. Anonymous Danbooru allows two, so
#    the server answers with a local scan: the two rarest tags go upstream
#    and the third is applied from each post's own tag list. Every returned
#    post must carry all three tags, the answer names the query that went
#    upstream, and it is complete.
r9 = payload(9)
posts9 = r9.get('posts')
check(isinstance(posts9, list) and bool(posts9)
      and all({'1girl', 'blue_hair', 'long_hair'} <= tagset(p) for p in posts9)
      and r9.get('upstream_query') == 'blue_hair long_hair'
      and r9.get('complete') is True
      and isinstance(r9.get('scanned'), int) and r9['scanned'] >= len(posts9),
      'search_posts: 3-tag query answered by a complete local scan')

# 10. get_tag_info on a tagger-era name: gold_footwear exists only in the
#     pinned WD14 vocabularies; Danbooru keeps it as a 0-post placeholder
#     row, which must be classified tagger_era with both snapshot sources.
info10 = payload(10)
check(info10.get('name') == 'gold_footwear'
      and info10.get('post_count') == 0
      and info10.get('wd14', {}).get('status') == 'tagger_era'
      and len(info10['wd14'].get('sources', [])) == 2,
      'get_tag_info: 0-post tagger-era name reports wd14 tagger_era + both sources')

# 11. search_tags fallback: with no live (post-carrying) Danbooru result,
#     wd14_hits must surface the WD14 snapshot names containing the query.
search11 = payload(11)
check(search11.get('wd14_hits')
      and any(h.get('name') == 'gold_footwear' and len(h.get('sources', [])) == 2
              for h in search11['wd14_hits']),
      'search_tags: dead-end query surfaces wd14_hits')

# 12. get_tag_profile: live distribution profile of a big tag. The sample
#     must be a real random draw (no rating filter, self/meta excluded) and
#     both frequency-ordered singles and lift-ranked pairs must come back.
prof = payload(12)
allt = prof.get('co_tags', []) + prof.get('ubiquitous', [])
check(prof.get('name') == 'arm_up' and prof.get('sample', 0) >= 100
      and prof.get('wd14', {}).get('status') == 'live',
      'get_tag_profile: arm_up sampled live')
check(bool(prof.get('ubiquitous')) and prof['ubiquitous'][0].get('freq', 0) >= 0.5,
      'get_tag_profile: corpus constants split into ubiquitous')
check(bool(prof.get('co_tags')) and prof['co_tags'][0].get('freq', 0) >= 0.1
      and all(e.get('category') != 5 for e in allt)
      and not any(e.get('tag') == 'arm_up' for e in allt),
      'get_tag_profile: freq-ordered co_tags, meta and self excluded')
check(bool(prof.get('top_pairs'))
      and all(isinstance(p.get('lift'), (int, float)) for p in prof['top_pairs']),
      'get_tag_profile: lift-ranked combinations present')

# 13. get_tags_info: batch exact lookup in one request — live name, 0-post
#     tagger-era placeholder row, and a genuinely missing name, all in one
#     response (search[name_normalize] comma list, verified live).
batch = payload(13)
found13 = {t.get('name'): t for t in batch.get('found', [])}
missing13 = {m.get('name'): m for m in batch.get('missing', [])}
check(found13.get('blue_hair', {}).get('post_count', 0) > 0
      and found13['blue_hair'].get('wd14', {}).get('status') == 'live',
      'get_tags_info: live name found with wd14 live')
check(found13.get('gold_footwear', {}).get('post_count') == 0
      and found13['gold_footwear'].get('wd14', {}).get('status') == 'tagger_era'
      and len(found13['gold_footwear'].get('wd14', {}).get('sources', [])) == 2,
      'get_tags_info: 0-post placeholder found, classified tagger_era + both sources')
check('not_a_real_tag_xyz' in missing13
      and missing13['not_a_real_tag_xyz'].get('wd14', {}).get('status') == 'unknown',
      'get_tags_info: absent name listed under missing with wd14 unknown')

# 14. get_tag_profile pair mode: exactly "<tag> <with>" (no order:, which
#     would 422 against the anonymous 2-tag cap), the 50 most recent joint
#     posts, both query tags excluded from every ranked section.
prof14 = payload(14)
ranked14 = (prof14.get('ubiquitous', []) + prof14.get('co_tags', [])
            + prof14.get('top_pairs', []))
ranked_names14 = [e.get('tag', e.get('pair', '')) for e in ranked14]
check(prof14.get('order') == 'recent'
      and prof14.get('with', {}).get('tag') == 'holding_weapon'
      and prof14.get('with', {}).get('post_count', 0) > 0,
      'get_tag_profile: pair mode reports order=recent + with descriptor')
check(prof14.get('sample', 0) >= 10
      and not any('arm_up' in n or 'holding_weapon' in n for n in ranked_names14),
      'get_tag_profile: pair mode excludes both query tags from rankings')
check(bool(prof14.get('ratings')),
      'get_tag_profile: pair mode reports the ratings mix')

# 15. get_tag_profile rating filter: the exempt rating: metatag narrows the
#     sample without counting against the tag cap.
prof15 = payload(15)
check(prof15.get('rating') == 'g' and prof15.get('ratings') == {'g': 1.0}
      and prof15.get('sample', 0) >= 10,
      'get_tag_profile: rating:g sample is all-g')

# 16. search_tags category filter: the API wants numeric ids; the server maps
#     the name so every row comes back a character (4).
tags16 = payload(16).get('tags')
check(bool(tags16) and all(t.get('category') == 4 for t in tags16),
      'search_tags: category=character returns only category-4 rows')

# 17. get_tag_info renamed_to: sailor_suit keeps a 0-post placeholder row and
#     an active alias; the consequent rides the row.
info17 = payload(17)
check(info17.get('name') == 'sailor_suit' and info17.get('post_count') == 0
      and info17.get('renamed_to') == 'sailor',
      'get_tag_info: 0-post renamed name carries renamed_to')

# 18. search_posts limit cap: rejected locally before any request.
err18 = payload(18)
check(err18.get('error') == 'post_search_failed'
      and 'too many posts requested' in err18.get('message', ''),
      'search_posts: limit over 20 rejected locally')

# 19. get_tag_profile accepts a valid colon-bearing name: a colon inside a
#     name is not metatag syntax, so the row resolves under the verbatim
#     name and the sample is drawn live with the tag's variable content.
#     (Known metatag keys such as order: or rating: stay rejected - pinned
#     by TestProfile_MetatagRejectionText at the unit layer.)
prof19 = payload(19)
check('error' not in prof19
      and prof19.get('name') == 'firefly_(honkai:_star_rail)'
      and prof19.get('sample', 0) > 0
      and bool(prof19.get('co_tags')),
      'get_tag_profile: colon-bearing tag name profiles live')

# 20. get_tag_profile pair mode applies the same rule to with: the sample
#     is the most recent joint posts of both colon-bearing names.
prof20 = payload(20)
check('error' not in prof20
      and prof20.get('with', {}).get('tag') == 'honkai:_star_rail'
      and prof20.get('order') == 'recent'
      and prof20.get('sample', 0) > 0,
      'get_tag_profile: pair mode accepts colon-bearing with tag')

# 21. get_tag_profile rejects edit-only syntax locally: artist:/character:
#     prefixes file a tag during an edit and can never be a tag name, so the
#     guard answers with the exact message before any request.
prof21 = payload(21)
check(prof21.get('error') == 'profile_failed'
      and prof21.get('message') == "profile takes a single exact tag name (e.g. 'arm_up'); metatags and multi-tag queries are not supported",
      'get_tag_profile: edit-only prefix rejected locally')

# 22. search_posts space-split diagnostic: a space inside one tag name is
#     the multi-tag syntax, so "blue hair" is two 0-post tokens (verified
#     live) and the answer is empty; the payload must name the
#     vocabulary-backed join in possible_tags (key order is pinned by
#     TestSearchPostsHandler_PossibleTagsRideThePayload at the unit layer).
r22 = payload(22)
check(r22.get('posts') == [] and r22.get('possible_tags') == ['blue_hair'],
      'search_posts: empty answer names the joined tag in possible_tags')

# 23. The same hint on a split answer: "blue hair order:random" is two
#     0-post tokens (verified live) plus a metatag that counts as a term, so
#     the scan sends one token (blue, 0 posts) with order:random, gets
#     nothing back and names the vocabulary-backed join instead of a bare
#     empty array.
r23 = payload(23)
check(r23.get('posts') == [] and r23.get('possible_tags') == ['blue_hair']
      and r23.get('upstream_query') == 'blue order:random'
      and r23.get('complete') is True,
      'search_posts: empty scan answer names the joined tag')

# 24. A genuinely dead query stays bare: no possible_tags key.
r24 = payload(24)
check(r24.get('posts') == [] and 'possible_tags' not in r24,
      'search_posts: dead query stays a bare empty array')

# 25. search_posts count mode: one /counts/posts.json request answers
#     {query,total} instead of listing posts. The total is Danbooru's own
#     count for the tag, so it must match the post_count check 4 read from
#     the tag row; posts are uploaded between the two calls, hence the
#     tolerance of 10. (The timed-out-count error and the local tag-limit
#     rejection are pinned at the unit layer.)
r25 = payload(25)
check(r25.get('query') == 'blue_hair'
      and isinstance(r25.get('total'), int)
      and r25['total'] > 0
      and abs(r25['total'] - tag.get('post_count', -1)) <= 10,
      'search_posts: count_only answers {query,total} matching the tag post_count')

# 26. get_related_tags ranks by lift. For a tag this size the first 10
#     entries all clear the support floor, so they must be sorted by lift;
#     the order must also follow frequency / post_count, which is the lift
#     formula without its site-wide factor (rounding may tie neighbours, so
#     only a strict drop of lift has to match a drop of the ratio). Lift
#     pushes corpus constants such as 1girl off the top, and meta tags stay
#     excluded.
rel26 = payload(26).get('related')
if not isinstance(rel26, list) or not rel26:
    check(False, 'get_related_tags: returns a non-empty list')
else:
    lifts26 = [e.get('lift') for e in rel26]
    check(all(isinstance(x, (int, float)) for x in lifts26)
          and lifts26 == sorted(lifts26, reverse=True)
          and all(e.get('category') != 5 for e in rel26),
          'get_related_tags: every entry carries lift, sorted descending, meta excluded')
    ratios26 = [e['frequency'] / e['post_count'] for e in rel26]
    check(all(ratios26[i] >= ratios26[i + 1] for i in range(len(rel26) - 1)
               if lifts26[i] > lifts26[i + 1]),
          'get_related_tags: order follows frequency / post_count')
    # A corpus constant such as 1girl sits near 1 (as often as chance);
    # arm_up's tag-specific companions measured 4-15 on 2026-11-28.
    check(rel26[0].get('tag') != '1girl' and isinstance(rel26[0].get('lift'), (int, float))
          and rel26[0]['lift'] >= 3,
          'get_related_tags: a tag-specific companion (lift >= 3) takes the top')

# 27. A second 3-tag scan: every post carries all three tags, the two
#     rarest (arm_up, sword) went upstream, and the answer is complete.
r27 = payload(27)
posts27 = r27.get('posts')
check(isinstance(posts27, list) and bool(posts27)
      and all({'1girl', 'arm_up', 'sword'} <= tagset(p) for p in posts27)
      and r27.get('upstream_query') == 'arm_up sword'
      and r27.get('complete') is True,
      'search_posts: 3-tag scan is complete and carries all three tags')

# 28. Three tags plus a metatag that counts as a term: order:score uses one
#     of the two terms an anonymous query may have, so the scan sends ONE
#     tag (the rarest, arm_up) with order:score and applies the other two
#     locally. Before the multi-tag change the same query was a Danbooru
#     422. complete may be false: five pages of the top-scored arm_up posts
#     need not hold three posts with both other tags.
r28 = payload(28)
posts28 = r28.get('posts')
check(isinstance(posts28, list)
      and r28.get('upstream_query') == 'arm_up order:score'
      and isinstance(r28.get('scanned'), int) and r28['scanned'] >= 1
      and r28.get('complete') in (True, False)
      and all({'1girl', 'arm_up', 'sword'} <= tagset(p) for p in posts28),
      'search_posts: a counting metatag shrinks the scan to one tag')

# 29. Colon-bearing names are content tags: both resolve through the batch
#     lookup and the rarest pair goes upstream under its canonical names.
r29 = payload(29)
posts29 = r29.get('posts')
check(isinstance(posts29, list) and bool(posts29)
      and all({'firefly_(honkai:_star_rail)', 'honkai:_star_rail', '1girl'} <= tagset(p) for p in posts29)
      and r29.get('upstream_query') == 'firefly_(honkai:_star_rail) honkai:_star_rail',
      'search_posts: colon-bearing tags are scanned as content tags')

# 30. Count mode over a scan reports the matches found, how many posts were
#     scanned and whether that is the whole answer; the scan is bounded at
#     5 pages of 200 posts. The pair listing holds more than that, so the
#     count is normally a lower bound (complete false).
r30 = payload(30)
check(isinstance(r30.get('total'), int) and r30['total'] >= 1
      and isinstance(r30.get('scanned'), int) and 1 <= r30['scanned'] <= 1000
      and r30.get('complete') in (True, False)
      and r30.get('query') == '1girl arm_up sword',
      'search_posts: count over a scan reports total, scanned and complete')

# 31. More than six content tags are refused locally, and the over-limit
#     error still names a space-split pair (no network round trip).
err31 = payload(31)
check(err31.get('error') == 'post_search_failed'
      and 'too many content tags: 7 (max 6' in err31.get('message', '')
      and "'blue hair' may be one tag: blue_hair" in err31.get('message', ''),
      'search_posts: 7 content tags refused locally with the joined-tag hint')

print()
if failures:
    sys.exit('[integration] %d check(s) FAILED' % len(failures))
print('[integration] all checks passed')
PYEOF

echo ""
echo "[integration] bootstrap guard: go run must not register volatile build paths"

# Preflight: a missing tool must fail loudly here — inside the assert
# pipelines below a broken powershell would read as "PATH clean" and pass.
for tool in go cygpath powershell; do
  if ! command -v "$tool" >/dev/null 2>&1; then
    echo "[integration] $tool is required for the bootstrap guard section" >&2
    exit 1
  fi
done

# user_path_raw prints the raw HKCU user PATH (REG_EXPAND_SZ, unexpanded) so
# the assertions below grep exactly what a bootstrap would have written.
user_path_raw() {
  powershell -NoProfile -Command "(Get-Item 'HKCU:\Environment').GetValue('Path','', 'DoNotExpandEnvironmentNames')" | tr -d '\r'
}

# assert_path_absent <desc> <needle>: hard-fail when the raw user PATH
# contains <needle> (case-insensitive literal substring).
assert_path_absent() {
  local desc="$1" needle="$2"
  if user_path_raw | grep -qiF -- "$needle"; then
    echo "[integration] FAIL $desc (user PATH contains: $needle)" >&2
    exit 1
  fi
  echo "  ok   $desc"
}

# go_run_version <VAR=value ...>: run "go run . version" once with the given
# per-command environment overrides, capturing the output and failing loudly
# when the command itself fails (set -e would otherwise abort without it).
go_run_version() {
  local rc=0 out
  out="$(env "$@" go run . version 2>&1)" || rc=$?
  if [ "$rc" -ne 0 ]; then
    echo "[integration] FAIL go run . version (rc=$rc; env overrides: $*)" >&2
    printf '%s\n' "$out" | sed 's/^/      /' >&2
    exit 1
  fi
}

# Case A: default cache locations. Running twice guarantees the hot-cache
# path executes: a cold first run compiles into Temp\go-build<N> and the
# second executes the cached binary straight from the go-build cache root
# (the <hash>-d dir); on an already-warm cache both runs are hot. Either way
# the written path contains "go-build", so one needle covers both. The
# per-command empty value is treated as unset by the guard, so the bootstrap
# decision really runs.
go_run_version DANBOORU_MCP_NO_BOOTSTRAP=
go_run_version DANBOORU_MCP_NO_BOOTSTRAP=
assert_path_absent "user PATH has no go-build entry after go run (cold+hot cache)" "go-build"

# Case B: a persisted custom GOCACHE (go env -w writes the go env file, not
# the environment). GOENV points the toolchain at a temp env file; the unique
# temp dir name is the needle so only this scenario's cache can match. The
# temp dir must NOT come from plain mktemp: Git Bash /tmp IS the system Temp
# dir, and an exe under Temp is skipped by the pre-fix Temp-only guard too,
# which would make this case vacuous. Inside the repo only the go-env-file
# layer can catch it; the trap removes it and .gitignore covers a stray one.
GUARD_TMP="$(mktemp -d "$PWD/.guard-tmp.XXXXXX")"
trap 'rm -f "$OUT"; rm -rf "$GUARD_TMP"' EXIT
mkdir -p "$GUARD_TMP/cache"
printf 'GOCACHE=%s\n' "$(cygpath -w "$GUARD_TMP/cache")" > "$GUARD_TMP/goenv"
go_run_version DANBOORU_MCP_NO_BOOTSTRAP= GOENV="$(cygpath -w "$GUARD_TMP/goenv")"
go_run_version DANBOORU_MCP_NO_BOOTSTRAP= GOENV="$(cygpath -w "$GUARD_TMP/goenv")"
assert_path_absent "user PATH has no custom GOCACHE entry after go run" "$(basename "$GUARD_TMP")"

echo "[integration] bootstrap guard checks passed"
