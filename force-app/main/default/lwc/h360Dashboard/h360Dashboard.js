import { LightningElement, track } from 'lwc';
import startScan     from '@salesforce/apex/H360_ScanOrchestrator.startScan';
import getScanStatus from '@salesforce/apex/H360_ScanOrchestrator.getScanStatus';
import getFindings   from '@salesforce/apex/H360_ScanOrchestrator.getFindings';
import getLatestScan from '@salesforce/apex/H360_ScanOrchestrator.getLatestScan';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';

const COLUMNS = [
    { label: 'Category',     fieldName: 'Category__c',      type: 'text',   sortable: true, initialWidth: 110 },
    { label: 'Class / Flow', fieldName: 'Class_Name__c',    type: 'text',   sortable: true, initialWidth: 200 },
    { label: 'Finding',      fieldName: 'Finding_Type__c',  type: 'text',   sortable: true, initialWidth: 220 },
    { label: 'Priority',     fieldName: 'Priority__c',      type: 'text',   sortable: true, initialWidth: 100 },
    { label: 'Phase',        fieldName: 'Phase__c',         type: 'text',   sortable: true, initialWidth: 120 },
    {
        label: 'Effort (hrs)', fieldName: 'Effort_Hours__c', type: 'number',
        sortable: true, initialWidth: 110,
        typeAttributes: { minimumFractionDigits: 2 }
    },
    { label: 'Status',       fieldName: 'Finding_Status__c', type: 'text',  initialWidth: 100 },
    {
        type: 'button', initialWidth: 100,
        typeAttributes: { label: 'Details', name: 'view_detail', variant: 'base', iconName: 'utility:preview' }
    }
];

const PROGRESS_LABELS = [
    'Starting full org scan...',
    'Scanning Apex classes...',
    'Scanning Flows...',
    'Analyzing metadata quality...',
    'Auditing integrations...',
    'Calculating readiness scores...',
    'Finalizing report...'
];

// Category icon mapping used in categoryScores getter
const CAT_CONFIG = {
    Apex:        { icon: 'utility:apex',           color: '#6366f1', bg: 'linear-gradient(135deg,#6366f1,#818cf8)' },
    Flow:        { icon: 'utility:flow',            color: '#0ea5e9', bg: 'linear-gradient(135deg,#0ea5e9,#38bdf8)' },
    Metadata:    { icon: 'utility:database',        color: '#10b981', bg: 'linear-gradient(135deg,#10b981,#34d399)' },
    Integration: { icon: 'utility:connected_apps',  color: '#f59e0b', bg: 'linear-gradient(135deg,#f59e0b,#fbbf24)' }
};

export default class OrgReadinessScanner extends LightningElement {

    @track state           = 'idle';
    @track scanResult      = null;
    @track allFindings     = [];
    @track filteredFindings = [];
    @track filterCategory  = '';
    @track filterPriority  = '';
    @track filterPhase     = '';
    @track errorMessage    = null;
    @track showModal       = false;
    @track selectedFinding = null;
    @track progressPct     = 0;
    @track scanStatusLabel = PROGRESS_LABELS[0];

    _scanResultId  = null;
    _pollTimer     = null;
    _progressTimer = null;
    _progressStep  = 0;
    MAX_POLLS      = 120;
    _pollCount     = 0;
    columns        = COLUMNS;

    disconnectedCallback() {
        this._clearTimers();
    }

    // ── State getters ────────────────────────────────────────────────

    get isIdle()      { return this.state === 'idle'; }
    get isScanning()  { return this.state === 'scanning'; }
    get isCompleted() { return this.state === 'completed'; }
    get hasError()    { return this.state === 'error'; }

    // ── Score getters ────────────────────────────────────────────────

    get overallScore() {
        return this.scanResult ? Math.round(this.scanResult.Overall_Score__c || 0) : 0;
    }

    get scoreColorStyle() {
        return '';   // always white — score banner has purple bg
    }

    get scoreLabel() {
        const s = this.overallScore;
        if (s >= 75) return '🟢 Headless Ready';
        if (s >= 50) return '🟡 Needs Work';
        return '🔴 Significant Work Required';
    }

    get totalHours() {
        return this.scanResult ? Math.round(this.scanResult.Total_Effort_Hours__c || 0) : 0;
    }

    /**
     * Count High priority findings directly from allFindings so the number
     * always matches what is visible in the datatable — not a rollup field
     * that may lag or be empty when the component first renders.
     */
    get highPriorityCount() {
        return this.allFindings.filter(f => f.Priority__c === 'High').length;
    }

    get progressBarStyle() {
        return 'width:' + Math.min(this.progressPct, 100) + '%';
    }

    /**
     * Builds the 4 category score card objects.
     * Each carries: id, name, score, icon, colorStyle, barStyle,
     * iconBgStyle, status, statusStyle.
     */
    get categoryScores() {
        if (!this.scanResult) return [];

        const buildCard = (id, name, rawScore) => {
            const score   = Math.round(rawScore || 0);
            const cfg     = CAT_CONFIG[id] || { icon: 'utility:info', color: '#6b7280', bg: '#e5e7eb' };

            // Score colour: green / amber / red
            const scoreColor = score >= 75 ? '#16a34a' : score >= 50 ? '#d97706' : '#dc2626';

            // Status pill colours
            let statusText, statusBg, statusColor;
            if (score >= 75) {
                statusText  = 'Healthy';
                statusBg    = '#dcfce7';
                statusColor = '#15803d';
            } else if (score >= 50) {
                statusText  = 'Needs work';
                statusBg    = '#fef3c7';
                statusColor = '#b45309';
            } else {
                statusText  = 'Critical';
                statusBg    = '#fee2e2';
                statusColor = '#b91c1c';
            }

            return {
                id,
                name,
                score,
                icon        : cfg.icon,
                colorStyle  : 'color:' + scoreColor,
                barStyle    : 'width:' + score + '%;background:' + cfg.color,
                iconBgStyle : 'background:' + cfg.bg,
                status      : statusText,
                statusStyle : 'background:' + statusBg + ';color:' + statusColor
            };
        };

        return [
            buildCard('Apex',        'Apex',        this.scanResult.Apex_Score__c),
            buildCard('Flow',        'Flow',         this.scanResult.Flow_Score__c),
            buildCard('Metadata',    'Metadata',     this.scanResult.Metadata_Score__c),
            buildCard('Integration', 'Integration',  this.scanResult.Integration_Score__c)
        ];
    }

    // ── Filter options ───────────────────────────────────────────────

    get categoryOptions() {
        return [
            { label: 'All categories', value: '' },
            { label: 'Apex',           value: 'Apex' },
            { label: 'Flow',           value: 'Flow' },
            { label: 'Metadata',       value: 'Metadata' },
            { label: 'Integration',    value: 'Integration' }
        ];
    }

    get priorityOptions() {
        return [
            { label: 'All priorities', value: '' },
            { label: 'High',           value: 'High' },
            { label: 'Medium',         value: 'Medium' },
            { label: 'Low',            value: 'Low' }
        ];
    }

    get phaseOptions() {
        return [
            { label: 'All phases',   value: '' },
            { label: 'Quick Win',    value: 'Quick Win' },
            { label: 'Refactor',     value: 'Refactor' },
            { label: 'Architecture', value: 'Architecture' }
        ];
    }

    get hasFindings() {
        return this.filteredFindings.length > 0;
    }

    // ── Event handlers ───────────────────────────────────────────────

    async handleStartScan() {
        this.state           = 'scanning';
        this.errorMessage    = null;
        this.progressPct     = 5;
        this._progressStep   = 0;
        this.scanStatusLabel = PROGRESS_LABELS[0];
        this._pollCount      = 0;

        try {
            this._scanResultId = await startScan();
            this._startProgressSimulation();
            this._startPolling();
        } catch (e) {
            this.state        = 'error';
            this.errorMessage = this._extractError(e);
            this._showToast('Scan Failed', this.errorMessage, 'error');
        }
    }

    handleCategoryCardClick(evt) {
        this.filterCategory = evt.currentTarget.dataset.category;
        this._applyFilters();
    }

    handleCategoryFilter(e) { this.filterCategory = e.detail.value; this._applyFilters(); }
    handlePriorityFilter(e) { this.filterPriority = e.detail.value; this._applyFilters(); }
    handlePhaseFilter(e)    { this.filterPhase    = e.detail.value; this._applyFilters(); }

    handleReset() {
        this._clearTimers();
        this.state            = 'idle';
        this._scanResultId    = null;
        this.scanResult       = null;
        this.allFindings      = [];
        this.filteredFindings = [];
        this.filterCategory   = '';
        this.filterPriority   = '';
        this.filterPhase      = '';
        this.errorMessage     = null;
        this.showModal        = false;
        this.selectedFinding  = null;
        this.progressPct      = 0;
        this._pollCount       = 0;
    }

    handleRowAction(e) {
        if (e.detail.action.name === 'view_detail') {
            this.selectedFinding = e.detail.row;
            this.showModal       = true;
        }
    }

    closeModal() {
        this.showModal       = false;
        this.selectedFinding = null;
    }

    // ── Private helpers ──────────────────────────────────────────────

    _startProgressSimulation() {
        this._progressTimer = setInterval(() => {
            if (this.progressPct < 88) {
                this.progressPct = Math.min(88,this.progressPct + Math.floor(Math.random() * 7) + 2);
                this._progressStep   = Math.min(this._progressStep + 1, PROGRESS_LABELS.length - 1);
                this.scanStatusLabel = PROGRESS_LABELS[this._progressStep];
            }
        }, 3500);
    }

    _startPolling() {
        this._pollTimer = setInterval(async () => {
            this._pollCount++;

            if (this._pollCount >= this.MAX_POLLS) {
                this._clearTimers();
                this.state        = 'error';
                this.errorMessage = 'Scan timed out after 10 minutes. Check Apex Jobs in Setup.';
                return;
            }

            try {
                const result = await getScanStatus({ scanResultId: this._scanResultId });

                if (result.Status__c === 'Completed') {
                    this._clearTimers();
                    this.progressPct     = 100;
                    this.scanStatusLabel = 'Scan complete!';

                    setTimeout(async () => {
                        this.scanResult = result;
                        await this._loadAllFindings();
                        this.state = 'completed';
                        this._showToast('Scan Complete', 'Your Headless 360 readiness report is ready!', 'success');
                    }, 800);

                } else if (result.Status__c === 'Failed') {
                    this._clearTimers();
                    this.state        = 'error';
                    this.errorMessage = 'Scan failed. Check Apex Jobs in Setup for details.';
                    this._showToast('Scan Failed', this.errorMessage, 'error');
                }

            } catch (e) {
                console.error('OrgReadinessScanner: poll error', e);
            }
        }, 5000);
    }

    async _loadAllFindings() {
        try {
            this.allFindings = await getFindings({ scanResultId: this._scanResultId, category: '' });
            this._applyFilters();
        } catch (e) {
            console.error('OrgReadinessScanner: getFindings error', e);
            this._showToast('Warning', 'Scores loaded but findings could not be retrieved.', 'warning');
        }
    }

    _applyFilters() {
        this.filteredFindings = this.allFindings.filter(f =>
            (!this.filterCategory || f.Category__c === this.filterCategory) &&
            (!this.filterPriority || f.Priority__c === this.filterPriority) &&
            (!this.filterPhase    || f.Phase__c    === this.filterPhase)
        );
    }

    _clearTimers() {
        if (this._pollTimer)    { clearInterval(this._pollTimer);    this._pollTimer    = null; }
        if (this._progressTimer){ clearInterval(this._progressTimer); this._progressTimer = null; }
    }

    _showToast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
    }

    _extractError(e) {
        if (e && e.body && e.body.message) return e.body.message;
        if (e && e.message) return e.message;
        return JSON.stringify(e);
    }
}