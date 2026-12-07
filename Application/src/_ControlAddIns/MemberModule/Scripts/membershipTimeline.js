(function () {
    "use strict";

    var DAY_MS = 86400000;
    var BURST_MS = 120000; // field changes saved by one user within two minutes read as one edit
    var OPEN_END_DAYS = 36525; // a date more than 100 years past today is off the ribbon's scale
    var CONTEXT_KEYS = ['new', 'regret', 'renew', 'upgrade', 'extend', 'cancel', 'autorenew', 'foreign'];
    var CATEGORIES = ['membership', 'member', 'card', 'subscription', 'change', 'other'];
    var CATEGORY_CAPTION = {
        membership: 'catMembership', member: 'catMember', card: 'catCard',
        subscription: 'catSubscription', change: 'catChange', other: 'catOther'
    };

    var state = Vue.reactive({
        ctx: null,          // { captions }
        data: null,         // raw payload, replaced wholesale on every SetTimelineData
        pending: false,
        cats: [],           // selected categories; empty = every category
        memberFilter: 0,    // member entry no., 0 = every member
        search: '',
        order: 'desc',
        selected: null,     // { kind: 'row', row } | { kind: 'period', period }
        hoverKey: null,     // stream row under the pointer - marks its date and period on the ribbon
        hoverPeriod: null,  // ribbon bar under the pointer - marks its events in the stream
        flashKey: null
    });

    // ---------- helpers (ISO dates, UTC math, so neither DST nor the browser zone shifts a date) ----------

    function dateSet(iso) { return !!iso && iso.length >= 10 && iso.slice(0, 10) !== '0001-01-01'; }

    function dayNo(iso) {
        return Date.UTC(+iso.slice(0, 4), +iso.slice(5, 7) - 1, +iso.slice(8, 10)) / DAY_MS;
    }

    function isoOfDay(n) { return new Date(n * DAY_MS).toISOString().slice(0, 10); }

    function addDays(iso, n) { return isoOfDay(dayNo(iso) + n); }

    // BC formats every date, time and amount shown. The ISO values are for sorting and placing only.

    function fmtDate(iso) {
        if (!dateSet(iso)) return '';
        var key = iso.slice(0, 10);
        var texts = state.data && state.data.dateText;
        return (texts && texts[key]) || key;
    }

    function fmtMonthShort(iso) {
        var names = state.ctx && state.ctx.monthsShort;
        return (names && names[+iso.slice(5, 7) - 1]) || iso.slice(0, 7);
    }

    function dayOfMonth(iso) { return dateSet(iso) ? String(+iso.slice(8, 10)) : ''; }

    function sub(text, a) { return String(text || '').replace('%1', a == null ? '' : a); }

    function cap(key) { return (state.ctx && state.ctx.captions[key]) || ''; }

    function initials(name) {
        var words = String(name || '').trim().split(/\s+/).filter(Boolean);
        if (!words.length) return '?';
        var first = words[0].charAt(0);
        var last = words.length > 1 ? words[words.length - 1].charAt(0) : '';
        return (first + last).toUpperCase();
    }

    function avatarHue(entryNo) { return 'av-' + (Math.abs(entryNo || 0) % 6); }

    function reducedMotion() {
        return window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches;
    }

    // ---------- membership periods ----------

    function contextKey(ordinal) { return CONTEXT_KEYS[ordinal] || 'new'; }

    function isRegretted(p) { return p.context === 1; }

    function isVoid(p) { return isRegretted(p) || p.blocked; }

    function isAwaiting(p) { return p.activateOnFirstUse && !dateSet(p.validFrom); }

    function isCut(p) {
        return !isVoid(p) && dateSet(p.validUntil) && dateSet(p.plannedUntil) && (p.plannedUntil > p.validUntil);
    }

    // One word for what happened to the period, or null when it runs as sold.
    function periodState(p) {
        if (isRegretted(p)) return 'regretted';
        if (p.blocked) return p.closedByEntryNo ? 'replaced' : 'blocked';
        if (isAwaiting(p)) return 'awaiting';
        if (isCut(p)) return p.cancelled ? 'cancelled' : 'replaced';
        return null;
    }

    function periodStateCaption(p) {
        var s = periodState(p);
        if (s === 'awaiting') return cap('awaitingFirstUse');
        return s ? cap(s) : '';
    }

    function periodColorKey(p) { return contextKey(isRegretted(p) ? p.originalContext : p.context); }

    function periodLabel(p) {
        var text = isRegretted(p) ? p.originalContextText : p.contextText;
        return p.membershipCode ? text + ' · ' + p.membershipCode : text;
    }

    function periodRange(p) {
        if (!dateSet(p.validFrom)) return '';
        return fmtDate(p.validFrom) + ' – ' + fmtDate(p.validUntil);
    }

    // The tail a cancel cut off its period.
    function cancelPieceTitle(c) {
        var title = cap('cancelledPeriod') + ' ' + fmtDate(c.from) + ' – ' + fmtDate(c.until);
        if (dateSet(c.cancelledOn)) title += '\n' + cap('cancelled') + ' ' + fmtDate(c.cancelledOn);
        return title;
    }

    function cancelledRange(e) {
        if (e.kind !== 'cancel' || !dateSet(e.cancelledFrom)) return '';
        return fmtDate(e.cancelledFrom) + ' – ' + fmtDate(e.cancelledUntil);
    }

    function membershipStatus(d) {
        if (d.membership.blocked) {
            var reason = String(d.membership.blockReasonText || '').trim();
            return { cls: 'st-blocked', text: reason ? cap('blocked') + ' · ' + reason : cap('blocked') };
        }
        var today = d.today;
        var live = d.periods.filter(function (p) { return !isVoid(p) && dateSet(p.validFrom) && dateSet(p.validUntil); });
        var current = live.filter(function (p) { return p.validFrom <= today && today <= p.validUntil; });
        if (current.length) {
            // Follow back-to-back periods, so a renewal that is already booked reads as unbroken cover.
            var end = current.reduce(function (m, p) { return p.validUntil > m ? p.validUntil : m; }, today);
            var extended = true;
            while (extended) {
                extended = false;
                live.forEach(function (p) {
                    if (p.validFrom <= addDays(end, 1) && p.validUntil > end) { end = p.validUntil; extended = true; }
                });
            }
            return { cls: 'st-active', text: sub(cap('activeUntil'), fmtDate(end)) };
        }
        var future = live.filter(function (p) { return p.validFrom > today; })
            .sort(function (a, b) { return a.validFrom < b.validFrom ? -1 : 1; });
        if (future.length) return { cls: 'st-future', text: sub(cap('startsOn'), fmtDate(future[0].validFrom)) };
        if (d.periods.some(function (p) { return !isVoid(p) && isAwaiting(p); }))
            return { cls: 'st-future', text: cap('awaitingFirstUse') };
        if (live.length) {
            var last = live.reduce(function (m, p) { return p.validUntil > m ? p.validUntil : m; }, '');
            return { cls: 'st-expired', text: sub(cap('expiredOn'), fmtDate(last)) };
        }
        return { cls: 'st-none', text: cap('noPeriod') };
    }

    // ---------- payload ----------

    function prepare(d) {
        var periodsById = Object.create(null);
        var membersByNo = Object.create(null);
        d.periods.forEach(function (p) { periodsById[p.id] = p; });
        d.members.forEach(function (m) { membersByNo[m.entryNo] = m; });
        d.events.forEach(function (e) {
            e.sortKey = e.at || '';
            e.ms = e.at ? (Date.parse(e.at) || 0) : 0;
            e.period = e.periodId ? (periodsById[e.periodId] || null) : null;
            e.member = e.memberEntryNo ? (membersByNo[e.memberEntryNo] || null) : null;
            var change = e.change || {};
            e.haystack = [e.title, e.details, e.createdBy, e.typeText, e.cardNo,
                e.member ? e.member.displayName : '', change.field, change.oldValue, change.newValue]
                .join(' ').toLowerCase();
        });
        d.periodsById = periodsById;
        return Vue.markRaw(d);
    }

    // ---------- BC entry points ----------

    window.SetContext = function (json) {
        state.ctx = JSON.parse(json);
    };

    window.SetTimelineData = function (json) {
        var d = prepare(JSON.parse(json));
        state.data = d;
        state.pending = false;
        if (state.memberFilter && !d.members.some(function (m) { return m.entryNo === state.memberFilter; }))
            state.memberFilter = 0;
        if (state.selected && state.selected.kind === 'period')
            state.selected = d.periodsById[state.selected.period.id] ? { kind: 'period', period: Vue.markRaw(d.periodsById[state.selected.period.id]) } : null;
        else
            state.selected = null;
    };

    function requestRefresh() {
        if (state.pending) return;
        state.pending = true;
        Microsoft.Dynamics.NAV.InvokeExtensibilityMethod('OnRequestData', []);
    }

    // ---------- rows: filter, sort, fold edits, group by month ----------

    function matches(e, withCategory) {
        if (withCategory && state.cats.length && state.cats.indexOf(e.category) < 0) return false;
        if (state.memberFilter && e.memberEntryNo !== state.memberFilter) return false;
        var q = state.search.trim().toLowerCase();
        if (q && e.haystack.indexOf(q) < 0) return false;
        return true;
    }

    function buildRows() {
        var d = state.data;
        if (!d) return [];
        var desc = state.order === 'desc';
        var list = d.events.filter(function (e) { return matches(e, true); });
        list.sort(function (a, b) {
            var k = (a.sortKey < b.sortKey) ? -1 : (a.sortKey > b.sortKey) ? 1 : (a.id - b.id);
            return desc ? -k : k;
        });

        var rows = [];
        list.forEach(function (e) {
            var last = rows[rows.length - 1];
            if (e.category === 'change' && e.change && last && last.category === 'change' &&
                last.lead.memberEntryNo === e.memberEntryNo && last.lead.createdBy === e.createdBy &&
                Math.abs(last.events[last.events.length - 1].ms - e.ms) <= BURST_MS) {
                last.events.push(e);
                return;
            }
            rows.push({ key: 'r' + e.id, category: e.category, lead: e, events: [e] });
        });
        return rows;
    }

    function groupRows(rows) {
        var groups = [];
        var current = null;
        var previousDate = null;
        rows.forEach(function (row) {
            var date = row.lead.date;
            var key = dateSet(date) ? date.slice(0, 7) : 'none';
            if (!current || current.key !== key) {
                current = {
                    key: key,
                    label: dateSet(date) ? (row.lead.monthText || key) : cap('noDate'),
                    rows: []
                };
                groups.push(current);
                previousDate = null;
            }
            row.showDate = (date !== previousDate);
            previousDate = date;
            current.rows.push(row);
        });
        return groups;
    }

    function scrollToRow(key) {
        Vue.nextTick(function () {
            var el = document.getElementById('tl-row-' + key);
            if (!el) return;
            el.scrollIntoView({ block: 'center', behavior: reducedMotion() ? 'auto' : 'smooth' });
            state.flashKey = key;
            setTimeout(function () { if (state.flashKey === key) state.flashKey = null; }, 1600);
        });
    }

    function clearFilters() {
        state.cats = [];
        state.memberFilter = 0;
        state.search = '';
    }

    // ---------- components ----------

    var MemberChip = {
        props: ['member', 'small'],
        computed: {
            initials: function () { return initials(this.member.displayName); },
            hue: function () { return avatarHue(this.member.entryNo); }
        },
        template: `
            <span class="tl-avatar" :class="[hue, { small: small }]" aria-hidden="true">{{ initials }}</span>`
    };

    var RibbonView = {
        components: { 'member-chip': MemberChip },
        props: ['rows'],
        computed: {
            captions: function () { return state.ctx.captions; },
            model: function () {
                var d = state.data;
                if (!d) return null;
                // Perpetual memberships end on 31-12-9999, and a typo can land centuries away. Such bars run to the right edge.
                var openAfter = dayNo(d.today) + OPEN_END_DAYS;
                function inScale(iso) { return dateSet(iso) && dayNo(iso) <= openAfter; }
                var days = [dayNo(d.today)];
                d.periods.forEach(function (p) {
                    if (inScale(p.validFrom)) days.push(dayNo(p.validFrom));
                    if (inScale(p.validUntil)) days.push(dayNo(p.validUntil) + 1);
                    if (inScale(p.plannedUntil)) days.push(dayNo(p.plannedUntil) + 1);
                });
                d.events.forEach(function (e) { if (inScale(e.date)) days.push(dayNo(e.date)); });
                var lo = Math.min.apply(null, days);
                var hi = Math.max.apply(null, days);
                if (hi - lo < 120) {
                    var mid = (lo + hi) / 2;
                    lo = mid - 60;
                    hi = mid + 60;
                }
                var pad = (hi - lo) * 0.025;
                lo -= pad;
                hi += pad;
                function pct(n) { return (n - lo) / (hi - lo) * 100; }
                function dayOrEdge(iso, offset) { return inScale(iso) ? dayNo(iso) + offset : hi; }

                // Each cancel link knows its own cut, so each cancel gets its own piece of the tail. A part no link
                // covers keeps the period's state, or reads as replaced when an upgrade or extension cut it.
                function tailPieces(p, end, tailEnd) {
                    if (tailEnd <= end) return [];
                    var cuts = (p.cancels || [])
                        .map(function (c) {
                            return { from: Math.max(dayOrEdge(c.from, 0), end), to: Math.min(dayOrEdge(c.until, 1), tailEnd), cancel: c };
                        })
                        .filter(function (c) { return c.to > c.from; })
                        .sort(function (a, b) { return a.from - b.from; });
                    if (!cuts.length)
                        return [{ key: 'tail', left: pct(end), width: pct(tailEnd) - pct(end), state: periodState(p), piece: false, cut: false, last: true, title: '' }];

                    var pieces = [];
                    if (cuts[0].from > end)
                        pieces.push({ from: end, to: cuts[0].from, state: p.closedByEntryNo ? 'replaced' : periodState(p), title: '' });
                    cuts.forEach(function (c) {
                        pieces.push({ from: c.from, to: c.to, state: 'cancelled', title: cancelPieceTitle(c.cancel) });
                    });
                    return pieces.map(function (piece, i) {
                        return {
                            key: 'tail' + i,
                            left: pct(piece.from),
                            width: pct(piece.to) - pct(piece.from),
                            state: piece.state,
                            piece: true,
                            cut: i > 0,
                            last: i === pieces.length - 1,
                            title: piece.title
                        };
                    });
                }

                // A lane is free once its last bar's tail has ended too.
                var laneEnds = [];
                var bars = d.periods
                    .filter(function (p) { return dateSet(p.validFrom) && dateSet(p.validUntil); })
                    .slice()
                    .sort(function (a, b) { return a.validFrom < b.validFrom ? -1 : a.validFrom > b.validFrom ? 1 : a.entryNo - b.entryNo; })
                    .map(function (p) {
                        var start = dayOrEdge(p.validFrom, 0);
                        var end = Math.max(dayOrEdge(p.validUntil, 1), start + 1);
                        var tailEnd = isCut(p) ? dayOrEdge(p.plannedUntil, 1) : end;
                        var lane = 0;
                        while (lane < laneEnds.length && laneEnds[lane] > start) lane++;
                        laneEnds[lane] = tailEnd;
                        return {
                            period: p,
                            lane: lane,
                            left: pct(start),
                            width: Math.max(pct(end) - pct(start), 0.5),
                            tails: tailPieces(p, end, tailEnd),
                            openEnd: !inScale(p.validUntil),
                            colorKey: periodColorKey(p),
                            voided: isVoid(p),
                            label: periodLabel(p),
                            title: periodLabel(p) + '\n' + periodRange(p) + (periodState(p) ? '\n' + periodStateCaption(p) : '')
                        };
                    });

                var span = hi - lo;
                var ticks = [];
                var first = isoOfDay(Math.ceil(lo));
                if (span > 1100) {
                    // BC dates end in year 9999, and dayNo reads four-digit years only.
                    for (var y = +first.slice(0, 4); y <= 9999; y++) {
                        var yd = dayNo(y + '-01-01');
                        if (yd > hi) break;
                        if (yd >= lo) ticks.push({ key: 'y' + y, left: pct(yd), label: String(y), major: true });
                    }
                } else {
                    var cursor = first.slice(0, 8) + '01';
                    var labelEvery = span > 500 ? 3 : 1;
                    for (var guard = 0; guard < 60; guard++) {
                        var md = dayNo(cursor);
                        if (md > hi) break;
                        if (md >= lo) {
                            var month = +cursor.slice(5, 7);
                            var labelled = ((month - 1) % labelEvery) === 0;
                            ticks.push({
                                key: 'm' + cursor,
                                left: pct(md),
                                major: month === 1,
                                label: labelled ? (month === 1 ? cursor.slice(0, 4) : fmtMonthShort(cursor)) : ''
                            });
                        }
                        var next = new Date(cursor + 'T00:00:00Z');
                        next.setUTCMonth(next.getUTCMonth() + 1);
                        cursor = next.toISOString().slice(0, 10);
                    }
                }

                return {
                    lo: lo,
                    hi: hi,
                    pct: pct,
                    bars: bars,
                    laneCount: Math.max(1, laneEnds.length),
                    ticks: ticks,
                    todayLeft: pct(dayNo(d.today) + 0.5)
                };
            },
            dots: function () {
                var m = this.model;
                if (!m) return [];
                return this.rows
                    .filter(function (row) { return dateSet(row.lead.date); })
                    .map(function (row) {
                        return {
                            key: row.key,
                            category: row.category,
                            left: m.pct(dayNo(row.lead.date) + 0.5),
                            title: row.lead.title + ' · ' + fmtDate(row.lead.date)
                        };
                    });
            },
            hoverRow: function () {
                if (!state.hoverKey) return null;
                for (var i = 0; i < this.rows.length; i++)
                    if (this.rows[i].key === state.hoverKey) return this.rows[i];
                return null;
            },
            hoverLeft: function () {
                var row = this.hoverRow;
                if (!row || !dateSet(row.lead.date) || !this.model) return null;
                return this.model.pct(dayNo(row.lead.date) + 0.5);
            },
            linkedPeriodId: function () {
                return (this.hoverRow && this.hoverRow.lead.periodId) || null;
            },
            lanesHeight: function () { return this.model.laneCount * 30; }
        },
        methods: {
            openPeriod: function (p) { state.selected = { kind: 'period', period: Vue.markRaw(p) }; },
            enterBar: function (p) { state.hoverPeriod = p.id; },
            leaveBar: function () { state.hoverPeriod = null; },
            jump: function (key) { scrollToRow(key); }
        },
        template: `
            <div class="tl-ribbon" v-if="model">
                <div class="rb-plot">
                    <div class="rb-grid">
                        <div v-for="t in model.ticks" :key="t.key" class="rb-gridline" :class="{ major: t.major }" :style="{ left: t.left + '%' }"></div>
                    </div>
                    <div class="rb-lanes" :style="{ height: lanesHeight + 'px' }">
                        <template v-for="b in model.bars" :key="b.period.id">
                            <button type="button" class="rb-bar"
                                :class="['ctx-' + b.colorKey, { voided: b.voided, 'has-tail': b.tails.length > 0, 'open-end': b.openEnd, linked: linkedPeriodId === b.period.id }]"
                                :style="{ left: b.left + '%', width: b.width + '%', top: (b.lane * 30 + 3) + 'px' }"
                                :title="b.title"
                                @click="openPeriod(b.period)" @mouseenter="enterBar(b.period)" @mouseleave="leaveBar()">
                                <span class="rb-label">{{ b.label }}</span>
                            </button>
                            <div v-for="t in b.tails" :key="b.period.id + '-' + t.key" class="rb-tail"
                                :class="['tail-' + t.state, { piece: t.piece, cut: t.cut, last: t.last }]"
                                :style="{ left: t.left + '%', width: t.width + '%', top: (b.lane * 30 + 3) + 'px' }"
                                :title="t.title || null"></div>
                        </template>
                        <div v-if="!model.bars.length" class="rb-empty">{{ captions.noPeriod }}</div>
                    </div>
                    <div class="rb-dots">
                        <button v-for="dot in dots" :key="dot.key" type="button" class="rb-dot" :class="'cat-' + dot.category"
                            :style="{ left: dot.left + '%' }" :title="dot.title" @click="jump(dot.key)"></button>
                    </div>
                    <div class="rb-today" :style="{ left: model.todayLeft + '%' }"><span>{{ captions.today }}</span></div>
                    <div v-if="hoverLeft !== null" class="rb-hover" :style="{ left: hoverLeft + '%' }"></div>
                </div>
                <div class="rb-axis">
                    <span v-for="t in model.ticks" :key="t.key" v-show="t.label" class="rb-tick" :class="{ major: t.major }" :style="{ left: t.left + '%' }">{{ t.label }}</span>
                </div>
            </div>`
    };

    var EventCard = {
        components: { 'member-chip': MemberChip },
        props: ['row'],
        computed: {
            captions: function () { return state.ctx.captions; },
            lead: function () { return this.row.lead; },
            isEdit: function () { return this.row.category === 'change' && !!this.lead.change; },
            title: function () {
                if (this.isEdit && this.row.events.length > 1)
                    return this.lead.title + ' · ' + sub(this.captions.fieldsChanged, this.row.events.length);
                return this.lead.title;
            },
            period: function () { return this.lead.period; },
            stateKey: function () { return this.period ? periodState(this.period) : null; },
            stateCaption: function () { return this.period ? periodStateCaption(this.period) : ''; },
            // The period's state belongs on the sale's card. A cancel or regret card's title already names it.
            flag: function () { return this.kind ? '' : this.stateCaption; },
            periodColor: function () { return this.period ? periodColorKey(this.period) : ''; },
            ctxLabel: function () { return this.period ? (isRegretted(this.period) ? this.period.originalContextText : this.period.contextText) : ''; },
            // A cancel or regret card shows what the event changed, not the period as it stands.
            kind: function () { return this.lead.kind || ''; },
            cancelledRange: function () { return cancelledRange(this.lead); },
            range: function () { return (this.period && !this.cancelledRange) ? periodRange(this.period) : ''; },
            planned: function () { return (this.period && !this.cancelledRange && isCut(this.period)) ? fmtDate(this.period.plannedUntil) : ''; },
            amount: function () {
                if (this.kind === 'regret' || this.kind === 'cancel')
                    return this.lead.refundAmountText ? this.captions.refund + ' ' + this.lead.refundAmountText : '';
                return this.period ? this.period.amountText : '';
            }
        },
        methods: {
            sub: sub,
            show: function (value) { return (value === '' || value == null) ? this.captions.emptyValue : value; }
        },
        template: `
            <div class="tl-card-head">
                <span class="tl-title">{{ title }}</span>
                <span v-if="lead.member" class="tl-who">
                    <member-chip :member="lead.member" small="true"></member-chip>{{ lead.member.displayName }}
                </span>
                <span v-if="lead.createdBy" class="tl-by">{{ sub(captions.by, lead.createdBy) }}</span>
            </div>
            <div v-if="isEdit" class="tl-diff">
                <template v-for="e in row.events" :key="e.id">
                    <span class="tl-diff-field">{{ e.change.field }}</span>
                    <span v-if="e.change.binary" class="tl-diff-values"><em>{{ captions.changed }}</em></span>
                    <span v-else class="tl-diff-values">
                        <s class="tl-old">{{ show(e.change.oldValue) }}</s><span class="tl-arrow">→</span><b class="tl-new">{{ show(e.change.newValue) }}</b>
                    </span>
                </template>
            </div>
            <div v-else-if="period" class="tl-facts">
                <span class="tl-ctx" :class="['ctx-' + periodColor, stateKey ? 'st-' + stateKey : '']">{{ ctxLabel }}</span>
                <span v-if="range" class="tl-fact">{{ range }}</span>
                <span v-if="cancelledRange" class="tl-fact tl-cancelled-range">{{ captions.cancelledPeriod }} <span>{{ cancelledRange }}</span></span>
                <span v-if="planned" class="tl-fact tl-planned">{{ captions.plannedUntil }} <s>{{ planned }}</s></span>
                <span v-if="period.membershipCode" class="tl-fact tl-code">{{ period.membershipCode }}</span>
                <span v-if="amount" class="tl-fact tl-num">{{ amount }}</span>
                <span v-if="flag" class="tl-flag" :class="'flag-' + stateKey">{{ flag }}</span>
            </div>
            <div v-else-if="lead.cardNo" class="tl-facts">
                <span class="tl-fact tl-code">{{ lead.cardNo }}</span>
            </div>
            <div v-else-if="lead.details" class="tl-details">{{ lead.details }}</div>`
    };

    var StreamView = {
        components: { 'event-card': EventCard },
        props: ['groups', 'count'],
        computed: {
            captions: function () { return state.ctx.captions; }
        },
        methods: {
            dayOfMonth: dayOfMonth,
            open: function (row) { state.selected = { kind: 'row', row: Vue.markRaw(row) }; },
            enter: function (row) { state.hoverKey = row.key; },
            leave: function (row) { if (state.hoverKey === row.key) state.hoverKey = null; },
            clearFilters: clearFilters,
            rowClass: function (row) {
                return ['cat-' + row.category, {
                    flash: state.flashKey === row.key,
                    linked: !!state.hoverPeriod && row.lead.periodId === state.hoverPeriod
                }];
            }
        },
        template: `
            <div class="tl-stream">
                <div v-if="!count" class="tl-empty">
                    <div>{{ captions.noEvents }}</div>
                    <button type="button" class="nav-btn" @click="clearFilters()">{{ captions.clearFilters }}</button>
                </div>
                <section v-for="g in groups" :key="g.key" class="tl-month">
                    <h2 class="tl-month-head">{{ g.label }}</h2>
                    <div v-for="row in g.rows" :key="row.key" :id="'tl-row-' + row.key" class="tl-row" :class="rowClass(row)">
                        <div class="tl-when">
                            <template v-if="row.showDate && row.lead.date">
                                <span class="tl-day">{{ dayOfMonth(row.lead.date) }}</span>
                                <span class="tl-wd">{{ row.lead.weekdayText }}</span>
                            </template>
                            <span class="tl-time">{{ row.lead.timeText }}</span>
                        </div>
                        <div class="tl-spine"><span class="tl-dot"></span></div>
                        <div class="tl-card" role="button" tabindex="0"
                            @click="open(row)" @keydown.enter="open(row)" @keydown.space.prevent="open(row)"
                            @mouseenter="enter(row)" @mouseleave="leave(row)" @focus="enter(row)" @blur="leave(row)">
                            <event-card :row="row"></event-card>
                        </div>
                    </div>
                </section>
            </div>`
    };

    var DetailCard = {
        components: { 'member-chip': MemberChip },
        computed: {
            captions: function () { return state.ctx.captions; },
            sel: function () { return state.selected; },
            row: function () { return this.sel.kind === 'row' ? this.sel.row : null; },
            lead: function () { return this.row ? this.row.lead : null; },
            period: function () { return this.sel.kind === 'period' ? this.sel.period : (this.lead ? this.lead.period : null); },
            headClass: function () {
                if (this.row) return 'cat-' + this.row.category;
                return 'ctx-' + periodColorKey(this.period) + (periodState(this.period) ? ' st-' + periodState(this.period) : '');
            },
            title: function () {
                if (this.row) return this.lead.title;
                return isRegretted(this.period) ? this.period.originalContextText : this.period.contextText;
            },
            subtitle: function () {
                if (this.row) {
                    var parts = [];
                    if (this.lead.atText) parts.push(this.lead.atText);
                    if (this.lead.createdBy) parts.push(sub(this.captions.by, this.lead.createdBy));
                    return parts.join(' · ');
                }
                return this.captions.entryNo + ' ' + this.period.entryNo + (this.period.description ? ' · ' + this.period.description : '');
            },
            badge: function () {
                if (this.row) return this.lead.typeText;
                return periodStateCaption(this.period);
            },
            eventRows: function () {
                if (!this.row) return [];
                var e = this.lead;
                var c = this.captions;
                var rows = [];
                if (e.kind === 'cancel') {
                    if (cancelledRange(e)) rows.push([c.cancelledPeriod, cancelledRange(e)]);
                    if (this.period && this.period.closedByEntryNo) rows.push([c.replaced, sub(c.replacedBy, this.period.closedByEntryNo)]);
                }
                if (e.refundAmountText) rows.push([c.refund, e.refundAmountText]);
                return rows;
            },
            entryHeading: function () { return (this.row && this.period) ? sub(this.captions.membershipEntry, this.period.entryNo) : ''; },
            periodRows: function () {
                var p = this.period;
                if (!p) return [];
                var c = this.captions;
                var rows = [];
                var stateCaption = periodStateCaption(p);
                var cancelShownAbove = !!(this.row && this.lead.kind === 'cancel');
                if (this.row) rows.push([c.status, (isRegretted(p) ? p.originalContextText : p.contextText) + (stateCaption ? ' · ' + stateCaption : '')]);
                if (dateSet(p.validFrom)) rows.push([c.valid, periodRange(p)]);
                if (isCut(p) && !cancelShownAbove) rows.push([c.plannedUntil, fmtDate(p.plannedUntil)]);
                if (p.cancelled && dateSet(p.cancelledDate) && !cancelShownAbove) rows.push([c.cancelled, fmtDate(p.cancelledDate)]);
                if (p.closedByEntryNo && !cancelShownAbove) rows.push([c.replaced, sub(c.replacedBy, p.closedByEntryNo)]);
                if (p.membershipCode) rows.push([c.membershipCode, p.membershipCode]);
                if (p.itemNo) rows.push([c.itemNo, p.itemNo]);
                rows.push([c.amountInclVat, p.amountText]);
                if (p.receiptNo) rows.push([c.receiptNo, p.receiptNo]);
                if (p.documentNo) rows.push([c.documentNo, p.documentNo]);
                if (!this.row) {
                    if (p.createdText) rows.push([c.created, p.createdText]);
                    rows.push([c.entryNo, String(p.entryNo)]);
                }
                return rows;
            },
            periodEvents: function () {
                if (this.row || !this.period) return [];
                var id = this.period.id;
                return state.data.events
                    .filter(function (e) { return e.periodId === id; })
                    .slice()
                    .sort(function (a, b) { return a.sortKey < b.sortKey ? -1 : a.sortKey > b.sortKey ? 1 : a.id - b.id; });
            },
            isEdit: function () { return !!(this.row && this.row.category === 'change' && this.lead.change); }
        },
        methods: {
            show: function (value) { return (value === '' || value == null) ? this.captions.emptyValue : value; },
            close: function () { state.selected = null; },
            goToEvent: function (e) {
                state.selected = null;
                var visible = state.data.events.some(function (x) { return x.id === e.id && matches(x, true); });
                if (!visible) clearFilters();
                // A folded edit is keyed by its first event, so look the row up after the filters settle.
                Vue.nextTick(function () {
                    var key = 'r' + e.id;
                    var rows = buildRows();
                    for (var i = 0; i < rows.length; i++)
                        for (var j = 0; j < rows[i].events.length; j++)
                            if (rows[i].events[j].id === e.id) key = rows[i].key;
                    scrollToRow(key);
                });
            }
        },
        template: `
            <div class="card-backdrop" @click.self="close()">
                <div class="detail-card" role="dialog" aria-modal="true">
                    <div class="card-head" :class="headClass">
                        <div class="card-head-text">
                            <div class="card-title">{{ title }}</div>
                            <div class="card-subtitle">{{ subtitle }}</div>
                            <span v-if="badge" class="card-badge">{{ badge }}</span>
                        </div>
                        <button type="button" class="card-close" @click="close()" :aria-label="captions.close">×</button>
                    </div>
                    <div v-if="row" class="card-section">
                        <div v-if="lead.member" class="card-member">
                            <member-chip :member="lead.member"></member-chip>
                            <div>
                                <div class="card-member-name">{{ lead.member.displayName }}</div>
                                <div class="card-member-meta">{{ lead.member.roleText }} · {{ lead.member.externalNo }}</div>
                            </div>
                        </div>
                        <div v-if="isEdit" class="tl-diff card-diff">
                            <template v-for="e in row.events" :key="e.id">
                                <span class="tl-diff-field">{{ e.change.field }}</span>
                                <span v-if="e.change.binary" class="tl-diff-values"><em>{{ captions.changed }}</em></span>
                                <span v-else class="tl-diff-values">
                                    <s class="tl-old">{{ show(e.change.oldValue) }}</s><span class="tl-arrow">→</span><b class="tl-new">{{ show(e.change.newValue) }}</b>
                                </span>
                            </template>
                        </div>
                        <template v-if="!isEdit">
                            <p v-for="e in row.events" :key="e.id" class="card-details">{{ e.details }}</p>
                        </template>
                        <div v-if="lead.cardNo" class="card-row"><span>{{ captions.card }}</span><b class="tl-code">{{ lead.cardNo }}</b></div>
                    </div>
                    <div v-if="eventRows.length" class="card-grid">
                        <div v-for="(r, i) in eventRows" :key="i" class="card-row"><span>{{ r[0] }}</span><b>{{ r[1] }}</b></div>
                    </div>
                    <div v-if="periodRows.length" class="card-grid">
                        <div v-if="entryHeading" class="card-section-title card-grid-title">{{ entryHeading }}</div>
                        <div v-for="(r, i) in periodRows" :key="i" class="card-row"><span>{{ r[0] }}</span><b>{{ r[1] }}</b></div>
                    </div>
                    <div v-if="periodEvents.length" class="card-section">
                        <div class="card-section-title">{{ captions.eventsInPeriod }}</div>
                        <button v-for="e in periodEvents" :key="e.id" type="button" class="card-event" :class="'cat-' + e.category" @click="goToEvent(e)">
                            <span class="card-event-dot"></span>
                            <span class="card-event-title">{{ e.title }}</span>
                            <span class="card-event-date">{{ e.atText }}</span>
                        </button>
                    </div>
                </div>
            </div>`
    };

    var TimelineApp = {
        components: { 'ribbon-view': RibbonView, 'stream-view': StreamView, 'detail-card': DetailCard, 'member-chip': MemberChip },
        data: function () { return { state: state }; },
        computed: {
            ready: function () { return !!(state.ctx && state.data); },
            captions: function () { return state.ctx.captions; },
            membership: function () { return state.data.membership; },
            status: function () { return membershipStatus(state.data); },
            rows: function () { return buildRows(); },
            groups: function () { return groupRows(this.rows); },
            facets: function () {
                var counts = Object.create(null);
                state.data.events.forEach(function (e) {
                    if (matches(e, false)) counts[e.category] = (counts[e.category] || 0) + 1;
                });
                var c = this.captions;
                return CATEGORIES
                    .filter(function (k) { return counts[k] || state.cats.indexOf(k) >= 0; })
                    .map(function (k) { return { key: k, label: c[CATEGORY_CAPTION[k]], count: counts[k] || 0, active: state.cats.indexOf(k) >= 0 }; });
            },
            eventCount: function () {
                return this.rows.reduce(function (n, row) { return n + row.events.length; }, 0);
            }
        },
        methods: {
            sub: sub,
            toggleCategory: function (key) {
                var i = state.cats.indexOf(key);
                if (i >= 0) state.cats.splice(i, 1); else state.cats.push(key);
            },
            toggleMember: function (m) { state.memberFilter = (state.memberFilter === m.entryNo) ? 0 : m.entryNo; },
            setOrder: function (order) { state.order = order; },
            refresh: requestRefresh
        },
        mounted: function () {
            window.addEventListener('keydown', function (keyEvent) {
                if (keyEvent.key === 'Escape') state.selected = null;
            });
        },
        template: `
            <div class="tl-app" v-if="ready">
                <div class="nav-bar">
                    <div class="view-toggle">
                        <button type="button" :class="{ active: state.order === 'desc' }" @click="setOrder('desc')">{{ captions.newestFirst }}</button>
                        <button type="button" :class="{ active: state.order === 'asc' }" @click="setOrder('asc')">{{ captions.oldestFirst }}</button>
                    </div>
                    <button type="button" class="nav-btn nav-refresh" :class="{ spinning: state.pending }" @click="refresh()" :title="captions.refresh" :aria-label="captions.refresh">
                        <svg viewBox="0 0 16 16" aria-hidden="true"><path d="M13.5 8a5.5 5.5 0 1 1-1.61-3.89" /><path d="M13.5 2.5v3h-3" /></svg>
                    </button>
                    <label class="tl-search">
                        <svg viewBox="0 0 16 16" aria-hidden="true"><circle cx="7" cy="7" r="4.5" /><path d="M10.5 10.5 14 14" /></svg>
                        <input id="tl-search-input" type="search" v-model="state.search" :placeholder="captions.search" :aria-label="captions.search" />
                    </label>
                    <div class="nav-left">
                        <span class="adm-code">{{ membership.externalNo }}</span>
                        <span class="adm-desc">{{ membership.membershipCode }}<template v-if="membership.membershipDescription"> · {{ membership.membershipDescription }}</template></span>
                    </div>
                </div>
                <div class="tl-strip">
                    <span class="tl-status" :class="status.cls">{{ status.text }}</span>
                    <div class="tl-members">
                        <button v-for="m in state.data.members" :key="m.entryNo" type="button" class="tl-member"
                            :class="{ active: state.memberFilter === m.entryNo, blocked: m.blocked }"
                            :title="m.externalNo" @click="toggleMember(m)">
                            <member-chip :member="m"></member-chip>
                            <span class="tl-member-text">
                                <span class="tl-member-name">{{ m.displayName || m.externalNo }}</span>
                                <span class="tl-member-role">{{ m.roleText }}</span>
                            </span>
                        </button>
                    </div>
                </div>
                <ribbon-view :rows="rows"></ribbon-view>
                <div class="tl-facets">
                    <button type="button" class="tl-facet facet-all" :class="{ active: !state.cats.length }" @click="state.cats = []">{{ captions.all }}</button>
                    <button v-for="f in facets" :key="f.key" type="button" class="tl-facet" :class="['cat-' + f.key, { active: f.active }]" @click="toggleCategory(f.key)">
                        <span class="tl-facet-dot"></span>{{ f.label }}<span class="tl-facet-count">{{ f.count }}</span>
                    </button>
                    <span class="tl-count">{{ sub(captions.events, eventCount) }}</span>
                </div>
                <stream-view :groups="groups" :count="eventCount"></stream-view>
                <detail-card v-if="state.selected"></detail-card>
            </div>
            <div class="tl-app tl-waiting" v-else></div>`
    };

    window.NPRMembershipTimeline = {
        mount: function (selector) {
            var app = Vue.createApp(TimelineApp);
            return app.mount(selector);
        }
    };
})();
