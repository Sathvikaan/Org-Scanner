import { LightningElement, api } from 'lwc';

// ─── Chart geometry constants ─────────────────────────────────────────────────
const CX      = 250;   // SVG centre X
const CY      = 255;   // SVG centre Y (slightly lower to balance labels)
const MAX_R   = 155;   // Outer grid radius
const LABEL_R = 198;   // Label distance from centre

// 5 axes starting from top (−90°) going clockwise, one per category
const ANGLES = [0, 1, 2, 3, 4].map(i => -Math.PI / 2 + i * (2 * Math.PI / 5));

const CATEGORIES = ['Apex', 'Flow', 'Metadata', 'Permission', 'Integration'];

// ─── Pure helpers ─────────────────────────────────────────────────────────────

/** X coordinate on a circle. */
function px(angle, r) {
    return parseFloat((CX + r * Math.cos(angle)).toFixed(2));
}

/** Y coordinate on a circle. */
function py(angle, r) {
    return parseFloat((CY + r * Math.sin(angle)).toFixed(2));
}

/** Colour based on score band. */
function scoreColor(s) {
    if (s >= 75) return '#22c55e';
    if (s >= 50) return '#f59e0b';
    return '#ef4444';
}

/** Status label based on score band. */
function scoreStatus(s) {
    if (s >= 75) return 'Healthy';
    if (s >= 50) return 'Needs Work';
    return 'Critical';
}

/** Clamp a value between 0 and 100. */
function clamp(v) {
    return Math.min(100, Math.max(0, Number(v) || 0));
}

/**
 * @class       H360RadarChart
 * @description Standalone LWC that renders a pentagon radar chart showing
 *              the five Headless 360 readiness scores.
 *              Accepts scores as @api properties — driven by any parent component.
 *
 *              Usage in parent HTML:
 *              <c-h360-radar-chart
 *                  apex-score={apexScore}
 *                  flow-score={flowScore}
 *                  metadata-score={metadataScore}
 *                  permission-score={permissionScore}
 *                  integration-score={integrationScore}>
 *              </c-h360-radar-chart>
 */
export default class H360RadarChart extends LightningElement {

    /** @description Apex readiness score (0–100). */
    @api apexScore        = 0;

    /** @description Flow readiness score (0–100). */
    @api flowScore        = 0;

    /** @description Metadata quality score (0–100). */
    @api metadataScore    = 0;

    /** @description Permission model score (0–100). */
    @api permissionScore  = 0;

    /** @description Integration health score (0–100). */
    @api integrationScore = 0;

    // ─── Computed chart data ──────────────────────────────────────────────────

    /**
     * @description Computes all SVG geometry and legend data in a single pass.
     *              Called on every render cycle.
     *              Returns a plain object consumed by the template.
     *
     * @return  Object containing grids, axes, dataPoints, dots, labels,
     *          levelLabels, and legend arrays.
     */
    get chartData() {
        const scores = [
            clamp(this.apexScore),
            clamp(this.flowScore),
            clamp(this.metadataScore),
            clamp(this.permissionScore),
            clamp(this.integrationScore)
        ];

        // ── Grid polygons at 25 / 50 / 75 / 100 ──────────────────────────────
        const grids = [25, 50, 75, 100].map(level => {
            const r    = level / 100 * MAX_R;
            const pts  = ANGLES.map(a => `${px(a, r)},${py(a, r)}`).join(' ');
            return { id: 'grid' + level, points: pts };
        });

        // ── Axis lines (centre → outer vertex) ───────────────────────────────
        const axes = ANGLES.map((a, i) => ({
            id : 'ax' + i,
            x1 : CX,
            y1 : CY,
            x2 : px(a, MAX_R),
            y2 : py(a, MAX_R)
        }));

        // ── Data polygon points ───────────────────────────────────────────────
        const dataPoints = ANGLES.map((a, i) => {
            const r = scores[i] / 100 * MAX_R;
            return `${px(a, r)},${py(a, r)}`;
        }).join(' ');

        // ── Dots at each data vertex ──────────────────────────────────────────
        const dots = ANGLES.map((a, i) => {
            const r = scores[i] / 100 * MAX_R;
            return { id: 'dot' + i, x: px(a, r), y: py(a, r) };
        });

        // ── Category name + score labels ──────────────────────────────────────
        const labels = CATEGORIES.map((name, i) => {
            const lx  = px(ANGLES[i], LABEL_R);
            const ly  = py(ANGLES[i], LABEL_R);

            // Decide text-anchor based on horizontal position relative to centre
            let anchor = 'middle';
            if (lx < CX - 15) anchor = 'end';
            else if (lx > CX + 15) anchor = 'start';

            const score = scores[i];
            return {
                nameId   : 'lname'  + i,
                scoreId  : 'lscore' + i,
                x        : lx,
                nameY    : ly - 5,
                scoreY   : ly + 13,
                anchor,
                name,
                scoreText: score + ' / 100',
                color    : scoreColor(score)
            };
        });

        // ── Grid level labels (along the top axis, just right of centre) ──────
        const levelLabels = [25, 50, 75, 100].map(level => {
            const r = level / 100 * MAX_R;
            return {
                id  : 'llv' + level,
                x   : CX + 6,
                y   : CY - r + 3,
                text: level
            };
        });

        // ── Legend cards below the chart ──────────────────────────────────────
        const legend = CATEGORIES.map((name, i) => {
            const score  = scores[i];
            const color  = scoreColor(score);
            const status = scoreStatus(score);
            return {
                id           : 'leg' + i,
                name,
                score,
                status,
                colorStyle   : `color:${color};font-weight:700`,
                barFillStyle : `width:${score}%;background:${color}`
            };
        });

        return { grids, axes, dataPoints, dots, labels, levelLabels, legend };
    }
}