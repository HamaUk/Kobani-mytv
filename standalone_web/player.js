const POCKETBASE_URL = 'https://api.optictv.cloud';

const CORS_PROXIES = [
    'https://thingproxy.freeboard.io/fetch/',
    'https://api.codetabs.com/v1/proxy/?quest=',
    'https://corsproxy.io/?',
    'https://api.allorigins.win/raw?url=',
    'https://cors.sh/?',
    'https://crossorigin.me/'
];

const NetworkEngine = {
    corsMode: localStorage.getItem('kobani_cors_mode') || 'auto',
    customProxy: localStorage.getItem('kobani_custom_proxy') || '',

    async fetchWithFallback(url, options = {}) {
        const mode = this.corsMode;
        
        // 1. Try Direct Fetch if not in proxy-only or custom modes
        if (mode !== 'proxy' && mode !== 'custom') {
            try {
                const directRes = await fetch(url, options);
                if (directRes.ok) {
                    const clone = directRes.clone();
                    const text = await clone.text();
                    if (!text.includes('Just a moment...') && !text.includes('Attention Required!')) {
                        return directRes;
                    }
                    console.warn('Direct fetch returned Cloudflare HTML, switching to proxy...');
                }
            } catch (e) {
                console.warn('Direct fetch failed, falling back to proxy...', e.message);
            }
        }

        // 2. Try Custom Proxy if configured
        if ((mode === 'custom' || mode === 'auto') && this.customProxy) {
            try {
                const proxyUrl = this.customProxy.includes('{url}')
                    ? this.customProxy.replace('{url}', encodeURIComponent(url))
                    : this.customProxy + encodeURIComponent(url);
                const proxyOptions = { ...options };
                const headers = { ...(proxyOptions.headers || {}) };
                delete headers['Cookie'];
                proxyOptions.headers = headers;
                
                const res = await fetch(proxyUrl, proxyOptions);
                if (res.ok) return res;
            } catch (e) {
                console.warn('Custom proxy failed:', e.message);
            }
        }

        // 3. Loop through public CORS Proxies
        for (const proxy of CORS_PROXIES) {
            try {
                const proxyUrl = proxy + encodeURIComponent(url);
                const proxyOptions = { ...options };
                const headers = { ...(proxyOptions.headers || {}) };
                delete headers['Cookie'];
                proxyOptions.headers = headers;

                const res = await fetch(proxyUrl, proxyOptions);
                if (res.ok) {
                    const clone = res.clone();
                    const text = await clone.text();
                    if (!text.includes('Just a moment...') && !text.includes('Attention Required!')) {
                        console.log(`Proxy ${proxy} succeeded for ${url}`);
                        return res;
                    }
                }
            } catch (e) {
                console.warn(`Proxy ${proxy} failed:`, e.message);
            }
        }

        throw new Error(`All network requests failed for ${url} across direct and ${CORS_PROXIES.length} CORS proxies.`);
    },

    resolveStreamUrl(sourceUrl) {
        if (!sourceUrl) return '';
        if (this.corsMode === 'custom' && this.customProxy) {
            return this.customProxy.includes('{url}')
                ? this.customProxy.replace('{url}', encodeURIComponent(sourceUrl))
                : this.customProxy + encodeURIComponent(sourceUrl);
        }
        if (this.corsMode === 'proxy') {
            const proxyBase = 'https://curly-pine-1899.mkoye461.workers.dev/?b64=';
            return proxyBase + btoa(sourceUrl);
        }
        const proxyBase = 'https://curly-pine-1899.mkoye461.workers.dev/?b64=';
        return proxyBase + btoa(sourceUrl);
    }
};

document.addEventListener('DOMContentLoaded', () => {
    I18nEngine.init();
    SettingsEngine.init();
    AppEngine.init();
    PWAEngine.init();
    CarouselEngine.init();
});

const SettingsEngine = {
    init() {
        this.bindEvents();
        this.loadSettings();
    },

    bindEvents() {
        // Open Settings Modal
        const openDesktop = document.getElementById('openSettingsBtnDesktop');
        const openMobile = document.getElementById('openSettingsBtnMobile');
        const openMobileTop = document.getElementById('openSettingsBtnMobileTop');
        const closeBtn = document.getElementById('closeSettingsBtn');
        const modal = document.getElementById('settings-modal');

        const openSettings = () => {
            modal.classList.add('active');
            document.body.style.overflow = 'hidden';
        };

        const closeSettings = () => {
            modal.classList.remove('active');
            document.body.style.overflow = '';
        };

        if (openDesktop) openDesktop.addEventListener('click', openSettings);
        if (openMobile) openMobile.addEventListener('click', openSettings);
        if (openMobileTop) openMobileTop.addEventListener('click', openSettings);
        if (closeBtn) closeBtn.addEventListener('click', closeSettings);

        // Theme Selector
        document.getElementById('themeSelector').addEventListener('change', (e) => {
            const theme = e.target.value;
            document.body.setAttribute('data-theme', theme);
            localStorage.setItem('kobani_theme', theme);
        });

        // Particles Toggle
        document.getElementById('toggleParticles').addEventListener('change', (e) => {
            const enabled = e.target.checked;
            localStorage.setItem('kobani_particles', enabled ? '1' : '0');
            if (enabled) {
                AppEngine.initParticles();
            } else {
                if (window.pJSDom && window.pJSDom.length > 0) {
                    window.pJSDom[0].pJS.fn.vendors.destroypJS();
                    window.pJSDom = [];
                }
            }
        });

        // Ambilight Toggle
        document.getElementById('toggleAmbilight').addEventListener('change', (e) => {
            const enabled = e.target.checked;
            localStorage.setItem('kobani_ambilight', enabled ? '1' : '0');
        });

        // CORS Mode Selector
        const corsSelector = document.getElementById('corsSelector');
        const customProxyCard = document.getElementById('customProxyCard');
        const customProxyInput = document.getElementById('customProxyInput');

        if (corsSelector) {
            corsSelector.addEventListener('change', (e) => {
                const mode = e.target.value;
                NetworkEngine.corsMode = mode;
                localStorage.setItem('kobani_cors_mode', mode);
                if (customProxyCard) {
                    customProxyCard.style.display = mode === 'custom' ? 'block' : 'none';
                }
            });
        }

        if (customProxyInput) {
            customProxyInput.addEventListener('input', (e) => {
                const val = e.target.value.trim();
                NetworkEngine.customProxy = val;
                localStorage.setItem('kobani_custom_proxy', val);
            });
        }


        // Clear Cache
        document.getElementById('clearCacheBtn').addEventListener('click', () => {
            if(confirm("Are you sure you want to clear the application cache? This will reset all settings.")) {
                localStorage.clear();
                window.location.reload();
            }
        });
    },

    loadSettings() {
        // Theme
        const theme = localStorage.getItem('kobani_theme') || 'default';
        document.getElementById('themeSelector').value = theme;
        document.body.setAttribute('data-theme', theme);

        // Particles
        const particlesEnabled = localStorage.getItem('kobani_particles') !== '0';
        document.getElementById('toggleParticles').checked = particlesEnabled;

        const ambilightEnabled = localStorage.getItem('kobani_ambilight') !== '0';
        document.getElementById('toggleAmbilight').checked = ambilightEnabled;

        // CORS Settings
        const corsMode = localStorage.getItem('kobani_cors_mode') || 'auto';
        const customProxy = localStorage.getItem('kobani_custom_proxy') || '';
        NetworkEngine.corsMode = corsMode;
        NetworkEngine.customProxy = customProxy;

        const corsSelector = document.getElementById('corsSelector');
        const customProxyCard = document.getElementById('customProxyCard');
        const customProxyInput = document.getElementById('customProxyInput');

        if (corsSelector) corsSelector.value = corsMode;
        if (customProxyCard) customProxyCard.style.display = corsMode === 'custom' ? 'block' : 'none';
        if (customProxyInput) customProxyInput.value = customProxy;

    }
};

const AppEngine = {
    allChannels: [],
    player: null,
    hls: null,
    telemetryInterval: null,

    init() {
        const particlesEnabled = localStorage.getItem('kobani_particles') !== '0';
        if (particlesEnabled) this.initParticles();
        
        this.initPlyr();
        this.bindEvents();
        this.initUIHideLogic();
        
        if (window.SpatialNavigation) {
            SpatialNavigation.init();
            SpatialNavigation.add({
                selector: '.focusable'
            });
            SpatialNavigation.makeFocusable();
        }

        this.fetchData();
    },

    initUIHideLogic() {
        this.uiTimeout = null;
        const playerModal = document.getElementById('player-modal');
        
        const showUI = () => {
            const uiElements = [
                document.querySelector('.player-header'),
                document.getElementById('server-selector'),
                document.querySelector('.player-overlay-controls')
            ];
            
            uiElements.forEach(el => {
                if (el) {
                    el.classList.remove('ui-hidden');
                    el.classList.add('player-ui-element');
                }
            });
            
            clearTimeout(this.uiTimeout);
            this.uiTimeout = setTimeout(() => {
                uiElements.forEach(el => {
                    if (el) el.classList.add('ui-hidden');
                });
            }, 6000);
        };

        // Bind events to reset timer on interaction
        playerModal.addEventListener('mousemove', showUI);
        playerModal.addEventListener('click', showUI);
        playerModal.addEventListener('touchstart', showUI);
        
        this.showUI = showUI;
    },

    initParticles() {
        if (window.particlesJS) {
            particlesJS('particles-js', {
                particles: {
                    number: { value: 40, density: { enable: true, value_area: 800 } },
                    color: { value: '#ffffff' },
                    shape: { type: 'circle' },
                    opacity: { value: 0.1, random: true },
                    size: { value: 3, random: true },
                    line_linked: { enable: true, distance: 150, color: '#ffffff', opacity: 0.05, width: 1 },
                    move: { enable: true, speed: 1, direction: 'none', random: true, straight: false, out_mode: 'out', bounce: false }
                },
                interactivity: {
                    detect_on: 'canvas',
                    events: { onhover: { enable: true, mode: 'grab' }, onclick: { enable: true, mode: 'push' }, resize: true },
                    modes: { grab: { distance: 140, line_linked: { opacity: 0.1 } }, push: { particles_nb: 4 } }
                },
                retina_detect: true
            });
        }
    },

    initPlyr() {
        // Now initialized dynamically in startStream for Quality mapping
    },

    async fetchData() {
        try {
            const initRes = await NetworkEngine.fetchWithFallback(`${POCKETBASE_URL}/api/kobani-init`, {
                method: 'GET',
                headers: { 'Accept': 'application/json', 'Content-Type': 'application/json' },
                mode: 'cors'
            });
            
            if (!initRes.ok) throw new Error(`HTTP ${initRes.status}`);
            const data = await initRes.json();
            if (data && Array.isArray(data) && data.length) {
                this.parseData(data);
                return;
            }
        } catch (e) {
            console.warn('Fast init failed, trying records...', e);
        }
        
        try {
            const res = await NetworkEngine.fetchWithFallback(`${POCKETBASE_URL}/api/collections/managedPlaylist/records?perPage=500`, {
                method: 'GET',
                headers: { 'Accept': 'application/json' },
                mode: 'cors'
            });
            if (!res.ok) throw new Error(`HTTP ${res.status}`);
            const data = await res.json();
            this.parseData(data.items || []);
        } catch (e) {
            console.error('All fetches failed, using mock data', e);
            this.parseData([
                { id: 1, name: 'Kobani 4K Live', group: 'Sports', url: 'https://test-streams.mux.dev/x36xhzz/x36xhzz.m3u8' },
                { id: 2, name: 'Kurdsat News', group: 'News', url: 'https://test-streams.mux.dev/x36xhzz/x36xhzz.m3u8' },
                { id: 3, name: 'Kurdsat Kids', group: 'Kids', url: 'https://test-streams.mux.dev/x36xhzz/x36xhzz.m3u8' }
            ]);
        }
    },

    parseData(items) {
        this.allChannels = (Array.isArray(items) ? items : []).filter(c => c).map((c, i) => ({
            id: String(c.id || `mock_${i}`),
            name: c.name || 'Unknown Channel', 
            group: c.group || c.category || 'General', 
            url: c.url || '', 
            url2: c.url2 || '',
            url2Name: c.url2Name || '',
            url3: c.url3 || '',
            url3Name: c.url3Name || '',
            logo: c.logo || c.icon_url || c.thumbnail || '',
            category: (c.group || c.category || 'general').toLowerCase(),
            collectionId: c.collectionId || ''
        }));

        const countEl = document.getElementById('total-channels-count');
        if(countEl) countEl.innerText = this.allChannels.length;

        const uniqueGroups = [...new Set(this.allChannels.map(c => c.group))].filter(Boolean);
        this.renderSidebar(uniqueGroups);
        const defaultGroup = uniqueGroups.length > 0 ? uniqueGroups[0] : 'all';
        this.setActiveGroup(defaultGroup);
        this.renderChannels(defaultGroup);
        
        // Hide Skeleton
        const skel = document.getElementById('skeleton-grid');
        const cont = document.getElementById('channels-container');
        if(skel) skel.style.display = 'none';
        if(cont) cont.style.display = 'grid';
    },

    renderSidebar(groupNames) {
        const sidebarNav = document.getElementById('sidebar-nav');
        
        let sidebarHtml = '';

        groupNames.forEach((groupName, index) => {
            const icon = this.getIconForGroup(groupName);
            const prefix = icon.startsWith('uil') ? 'uil' : 'fas';
            const isActive = index === 0 ? 'active' : '';
            sidebarHtml += `<a href="#" class="nav-item focusable ${isActive}" data-group="${groupName}"><div class="nav-icon"><i class="${prefix} ${icon}"></i></div><span>${groupName}</span></a>`;
        });

        if (sidebarNav) sidebarNav.innerHTML = sidebarHtml;

        document.querySelectorAll('.nav-item').forEach(item => {
            item.addEventListener('click', (e) => {
                e.preventDefault();
                const groupId = item.getAttribute('data-group');
                this.setActiveGroup(groupId);
            });
        });
    },

    setActiveGroup(groupId) {
        // Desktop Nav
        document.querySelectorAll('.nav-item').forEach(nav => nav.classList.remove('active'));
        document.querySelectorAll(`.nav-item[data-group="${groupId}"]`).forEach(nav => nav.classList.add('active'));
        
        // Mobile Nav
        document.querySelectorAll('.gnav-item').forEach(nav => {
            if(nav.id !== 'openSettingsBtnMobile') {
                nav.classList.remove('active');
            }
        });
        document.querySelectorAll(`.gnav-item[data-nav="${groupId}"]`).forEach(nav => nav.classList.add('active'));

        // Toggle Featured Carousel and Body classes based on Tab
        const carousel = document.getElementById('featured-carousel');
        const uniqueGroups = [...new Set(this.allChannels.map(c => c.group))].filter(Boolean);
        const defaultGroup = uniqueGroups.length > 0 ? uniqueGroups[0] : 'all';

        if (groupId === 'all' || groupId === defaultGroup) {
            if (carousel) carousel.style.display = 'block';
            document.body.classList.remove('tab-movie');
        } else if (groupId === 'movie') {
            if (carousel) carousel.style.display = 'none';
            document.body.classList.add('tab-movie');
        } else {
            if (carousel) carousel.style.display = 'none';
            document.body.classList.remove('tab-movie');
        }

        // Render matching channels
        
        let mobileCat = 'all';
        if(groupId.toLowerCase().includes('sport')) mobileCat = 'sport';
        if(groupId.toLowerCase().includes('movie')) mobileCat = 'movie';
        
        document.querySelectorAll(`.gnav-item[data-nav="${mobileCat}"]`).forEach(nav => nav.classList.add('active'));

        // Update Title
        const titleEl = document.getElementById('category-title');
        if (titleEl) {
            const groupText = (groupId === 'all') ? defaultGroup : groupId;
            titleEl.innerText = groupText;
            titleEl.setAttribute('data-text', groupText);
        }
        
        this.renderChannels(groupId);
    },

    getIconForGroup(name) {
        name = name.toLowerCase();
        if (name.includes('sport')) return 'uil-football';
        if (name.includes('news')) return 'fa-newspaper';
        if (name.includes('movie') || name.includes('cinema')) return 'fa-film';
        if (name.includes('music')) return 'fa-music';
        if (name.includes('kid')) return 'fa-child';
        if (name.includes('doc')) return 'fa-globe';
        return 'fa-tv';
    },

    renderChannels(groupId, searchTerm = '') {
        const container = document.getElementById('channels-container');
        if (!container) return;
        
        container.innerHTML = '';
        
        let filtered = this.allChannels;
        const uniqueGroups = [...new Set(this.allChannels.map(c => c.group))].filter(Boolean);
        const defaultGroup = uniqueGroups.length > 0 ? uniqueGroups[0] : 'all';
        const targetGroup = (groupId === 'all') ? defaultGroup : groupId;

        if (targetGroup !== 'all') {
            if (targetGroup === 'sport' || targetGroup === 'movie') {
                 // Fuzzy match for mobile categories
                 filtered = filtered.filter(c => c.group.toLowerCase().includes(targetGroup));
            } else {
                 // Exact match for desktop sidebar
                 filtered = filtered.filter(c => (c.group || c.category || 'General') === targetGroup);
            }
        }
        if (searchTerm) {
            filtered = filtered.filter(c => c.name.toLowerCase().includes(searchTerm.toLowerCase()));
        }

        filtered.forEach(channel => {
            const isExternal = channel.logo && (channel.logo.startsWith('http') || channel.logo.startsWith('data:'));
            const logoUrl = isExternal ? channel.logo : 
                           (channel.logo && channel.collectionId && channel.id) ? 
                           `${POCKETBASE_URL}/api/files/${channel.collectionId}/${channel.id}/${channel.logo}` : 
                           'https://via.placeholder.com/150?text=No+Logo';

            const card = document.createElement('div');
            card.className = 'channel-card-android focusable';
            card.innerHTML = `
                <div class="card-tile-android">
                    <img src="${logoUrl}" onerror="this.onerror=null; this.src='https://via.placeholder.com/150?text=No+Logo'">
                </div>
                <div class="card-name-android">${channel.name}</div>
            `;

            card.addEventListener('click', () => this.openPlayer(channel, logoUrl));
            container.appendChild(card);
        });
        
        if (window.SpatialNavigation) SpatialNavigation.makeFocusable();
    },

    openPlayer(channel, logoUrl) {
        const modal = document.getElementById('player-modal');
        modal.classList.add('active');
        document.body.style.overflow = 'hidden';

        document.getElementById('modal-channel-title').innerText = channel.name;
        
        // Populate Related Channels
        const related = this.allChannels.filter(c => c.group === channel.group && c.id !== channel.id).slice(0, 10);
        const relatedContainer = document.getElementById('related-list');
        if(relatedContainer) {
            relatedContainer.innerHTML = related.map(r => {
                const rLog = r.logo && r.logo.startsWith('http') ? r.logo : (r.logo && r.collectionId ? `${POCKETBASE_URL}/api/files/${r.collectionId}/${r.id}/${r.logo}` : 'https://via.placeholder.com/150');
                return `
                    <div class="related-item focusable" onclick="AppEngine.openPlayerFromRelated('${r.id}')">
                        <div class="related-thumb"><img src="${rLog}" onerror="this.style.display='none'"></div>
                        <div class="related-info">
                            <div class="rel-title">${r.name}</div>
                            <div class="rel-group">${r.group}</div>
                        </div>
                    </div>
                `;
            }).join('');
        }

        this.startStream(channel);
    },

    openPlayerFromRelated(id) {
        const channel = this.allChannels.find(c => c.id === String(id));
        if (channel) {
            const logoUrl = channel.logo && channel.logo.startsWith('http') ? channel.logo : (channel.logo && channel.collectionId ? `${POCKETBASE_URL}/api/files/${channel.collectionId}/${channel.id}/${channel.logo}` : '');
            this.openPlayer(channel, logoUrl);
        }
    },


    triggerAutoFailover() {
        if (!this.currentChannel) return;
        const validUrls = [
            { index: 0, url: this.currentChannel.url, name: 'Server 1' }
        ];
        if (this.currentChannel.url2) validUrls.push({ index: 1, url: this.currentChannel.url2, name: this.currentChannel.url2Name || 'Server 2' });
        if (this.currentChannel.url3) validUrls.push({ index: 2, url: this.currentChannel.url3, name: this.currentChannel.url3Name || 'Server 3' });

        if (validUrls.length <= 1) {
            this.showPlayerError('Channel is offline and no backup servers are available.');
            return;
        }

        const nextServer = this.activeServerIndex + 1;
        if (nextServer >= validUrls.length) {
            this.showPlayerError('All servers failed. Channel is currently offline.');
            return;
        }

        console.log(`Stream Failed. Auto-Healing to Server ${nextServer + 1}...`);
        this.showToast(`Auto-healing stream: Switching to Backup Server ${nextServer + 1}...`, 'fa-tools');
        this.startStream(this.currentChannel, nextServer);
    },

    showToast(message, iconClass = 'fa-info-circle') {
        const container = document.getElementById('toast-container');
        if (!container) return;
        
        const toast = document.createElement('div');
        toast.className = 'toast';
        toast.innerHTML = `<i class="fas ${iconClass}"></i> <span>${message}</span>`;
        container.appendChild(toast);
        
        setTimeout(() => {
            toast.classList.add('fade-out');
            setTimeout(() => {
                if (toast.parentElement) toast.remove();
            }, 300);
        }, 3000);
    },

    runAmbilight() {
        if (localStorage.getItem('kobani_ambilight') === '0') {
            requestAnimationFrame(() => this.runAmbilight());
            return;
        }
        
        const video = document.getElementById('main-player');
        const canvas = document.getElementById('ambilight-canvas');
        if (!video || !canvas || video.paused || video.ended) return;
        
        try {
            const ctx = canvas.getContext('2d', { alpha: false, willReadFrequently: true });
            ctx.drawImage(video, 0, 0, canvas.width, canvas.height);
        } catch (e) {
            // Silently ignore Tainted Canvas CORS errors if the provider blocks it
        }
        requestAnimationFrame(() => this.runAmbilight());
    },

    initAmbilight() {
        const canvas = document.getElementById('ambilight-canvas');
        if (canvas) {
            canvas.width = 160;
            canvas.height = 90;
            this.runAmbilight();
        }
    },

    startStream(channel, serverIndex = 0) {
        this.currentChannel = channel;
        this.activeServerIndex = serverIndex;
        
        // Build valid servers array
        const validUrls = [
            { index: 0, url: channel.url, name: 'Server 1' }
        ];
        if (channel.url2) validUrls.push({ index: 1, url: channel.url2, name: channel.url2Name || 'Server 2' });
        if (channel.url3) validUrls.push({ index: 2, url: channel.url3, name: channel.url3Name || 'Server 3' });

        // Setup Server Selector UI
        const selectorContainer = document.getElementById('server-selector');
        if (selectorContainer) {
            if (validUrls.length > 1) {
                selectorContainer.style.display = 'flex';
                selectorContainer.innerHTML = validUrls.map(s => `
                    <div class="server-pill focusable ${s.index === this.activeServerIndex ? 'active' : ''}" data-index="${s.index}">
                        ${s.index === this.activeServerIndex ? '<i class="fas fa-play-circle"></i>' : '<i class="fas fa-server"></i>'} 
                        ${s.name}
                    </div>
                `).join('');
                
                // Bind click events to pills
                const modalOpenTime = Date.now();
                const pills = selectorContainer.querySelectorAll('.server-pill');
                pills.forEach(p => {
                    p.addEventListener('click', (e) => {
                        if (Date.now() - modalOpenTime < 500) return; // Prevent TV Remote D-Pad Enter keyup ghost-clicks
                        const newIdx = parseInt(e.currentTarget.getAttribute('data-index'));
                        if (newIdx !== this.activeServerIndex) {
                            console.log(`Manually switching to Server ${newIdx + 1}`);
                            this.startStream(this.currentChannel, newIdx);
                        }
                    });
                });
            } else {
                selectorContainer.style.display = 'none';
                selectorContainer.innerHTML = '';
            }
        }

        const titleEl = document.getElementById('modal-channel-title');
        if(titleEl) titleEl.innerText = channel.name;

        // Clean up DOM and HLS to prevent corruption
        if (this.showUI) this.showUI(); // Wake up UI when stream starts
        
        try {
            if (this.player) {
                this.player.destroy();
                this.player = null;
            }
        } catch (e) { console.warn("Plyr destroy error", e); }
        
        try {
            if (this.hls) {
                this.hls.destroy();
                this.hls = null;
            }
        } catch (e) { console.warn("HLS destroy error", e); }

        const wrapper = document.querySelector('.video-engine-wrapper');
        const oldVideo = document.getElementById('main-player');
        if (oldVideo) oldVideo.remove();
        
        const oldError = wrapper.querySelector('.player-error-overlay');
        if (oldError) oldError.remove();

        const video = document.createElement('video');
        video.id = 'main-player';
        video.className = 'plyr-engine';
        video.crossOrigin = 'anonymous';
        video.playsInline = true;
        
        const diag = document.getElementById('diagnostics-widget');
        wrapper.insertBefore(video, diag);
        
        let sourceUrl = validUrls[this.activeServerIndex] ? validUrls[this.activeServerIndex].url : channel.url;
        
        // Obfuscate or proxy the stream URL based on NetworkEngine settings
        const proxySource = NetworkEngine.resolveStreamUrl(sourceUrl);

        if (Hls.isSupported() && !sourceUrl.toLowerCase().includes('.mp4')) {
            this.hls = new Hls({
                maxBufferLength: 30,
                maxMaxBufferLength: 60,
                enableWorker: true
            });
            
            this.hls.loadSource(proxySource);
            
            this.hls.attachMedia(video);
            
            this.hls.on(Hls.Events.MANIFEST_PARSED, () => {
                // Map HLS Levels for Plyr Quality Selector
                const availableQualities = this.hls.levels.map(l => l.height);
                availableQualities.unshift(0); // 0 = Auto

                this.player = new Plyr(video, {
                    controls: ['play-large', 'play', 'progress', 'current-time', 'mute', 'volume', 'settings', 'pip', 'airplay', 'fullscreen'],
                    settings: ['quality', 'speed'],
                    quality: {
                        default: 0,
                        options: availableQualities,
                        forced: true,
                        onChange: (newQuality) => {
                            if (newQuality === 0) {
                                this.hls.currentLevel = -1; // Auto
                            } else {
                                this.hls.levels.forEach((level, levelIndex) => {
                                    if (level.height === newQuality) {
                                        this.hls.currentLevel = levelIndex;
                                    }
                                });
                            }
                        }
                    },
                    keyboard: { focused: true, global: true },
                    i18n: { qualityLabel: { 0: 'Auto' } }
                });

                video.play().catch(e => console.error(e));
                this.startTelemetry();
                this.initAmbilight();
            });

            this.hls.on(Hls.Events.LEVEL_SWITCHED, (event, data) => {
                const level = this.hls.levels[data.level];
                if(level) {
                    const resEl = document.getElementById('stat-res');
                    const bitEl = document.getElementById('stat-bitrate');
                    if(resEl) resEl.innerText = `${level.height}p`;
                    if(bitEl) bitEl.innerText = `${(level.bitrate / 1000000).toFixed(2)} Mbps`;
                }
            });

            // Error handling with auto-recovery and visual feedback
            this.hls.on(Hls.Events.ERROR, (event, data) => {
                if (data.fatal) {
                    console.warn('Fatal HLS Error:', data.type);
                    if (data.type === Hls.ErrorTypes.NETWORK_ERROR || data.type === Hls.ErrorTypes.MEDIA_ERROR) {
                        this.triggerAutoFailover();
                    } else {
                        this.showPlayerError('This channel is unavailable.');
                        this.hls.destroy();
                    }
                }
            });

        } else if (video.canPlayType('application/vnd.apple.mpegurl') || sourceUrl.includes('.mp4') || sourceUrl.includes('.ts')) {
            video.src = sourceUrl.includes('.mp4') || sourceUrl.includes('.ts') ? sourceUrl : proxySource;
            this.player = new Plyr(video, {
                controls: ['play-large', 'play', 'progress', 'current-time', 'mute', 'volume', 'settings', 'fullscreen'],
                settings: ['speed'],
                keyboard: { focused: true, global: true }
            });
            video.addEventListener('loadedmetadata', () => {
                video.play().catch(e => console.error(e));
                this.startTelemetry();
            });
        }
    },

    showPlayerError(msg) {
        const wrapper = document.querySelector('.video-engine-wrapper');
        if (!wrapper) return;
        
        // Remove old error overlay if exists
        const old = wrapper.querySelector('.player-error-overlay');
        if (old) old.remove();
        
        const overlay = document.createElement('div');
        overlay.className = 'player-error-overlay';
        overlay.innerHTML = `
            <div style="display:flex;flex-direction:column;align-items:center;justify-content:center;height:100%;color:#fff;text-align:center;padding:2rem;background:rgba(0,0,0,0.85);position:absolute;top:0;left:0;right:0;bottom:0;z-index:5;border-radius:12px;">
                <i class="fas fa-exclamation-triangle" style="font-size:3rem;color:#ff4757;margin-bottom:1rem;"></i>
                <h3 style="margin:0 0 0.5rem;font-family:'Space Grotesk',sans-serif;">Channel Unavailable</h3>
                <p style="margin:0;opacity:0.7;font-size:0.9rem;">${msg}</p>
            </div>
        `;
        wrapper.appendChild(overlay);
    },

    closePlayer() {
        const modal = document.getElementById('player-modal');
        if(modal) modal.classList.remove('active');
        document.body.style.overflow = '';
        
        // Remove error overlay
        const errOverlay = document.querySelector('.player-error-overlay');
        if (errOverlay) errOverlay.remove();
        
        const video = document.getElementById('main-player');
        if(video) video.pause();
        if (this.hls) {
            this.hls.destroy();
            this.hls = null;
        }
        if(video) video.src = '';

        clearInterval(this.telemetryInterval);
    },

    startTelemetry() {
        clearInterval(this.telemetryInterval);
        this.telemetryInterval = setInterval(() => {
            const video = document.getElementById('main-player');
            if (video && this.hls) {
                const latency = this.hls.latency ? this.hls.latency.toFixed(2) : 0;
                let buffer = 0;
                if (video.buffered.length > 0) {
                    buffer = video.buffered.end(video.buffered.length - 1) - video.currentTime;
                }
                
                const latEl = document.getElementById('stat-latency');
                const bufEl = document.getElementById('stat-buffer');
                if(latEl) latEl.innerText = `${latency}s`;
                if(bufEl) bufEl.innerText = `${buffer.toFixed(1)}s`;
            }
        }, 2000);
    },

    bindEvents() {
        const closePlayerBtn = document.getElementById('closePlayerBtn');
        if(closePlayerBtn) closePlayerBtn.addEventListener('click', () => this.closePlayer());
        
        // Smart TV Remote 'Back' or 'Escape'
        document.addEventListener('keydown', (e) => {
            if (e.key === 'Escape' || e.key === 'Backspace' || e.keyCode === 10009 || e.keyCode === 461 || e.keyCode === 27) {
                if (document.getElementById('player-modal').classList.contains('active')) {
                    e.preventDefault();
                    this.closePlayer();
                } else if (document.getElementById('settings-modal').classList.contains('active')) {
                    e.preventDefault();
                    document.getElementById('settings-modal').classList.remove('active');
                    document.body.style.overflow = '';
                }
            }
        });
        
        const toggleStatsBtn = document.getElementById('toggleStatsBtn');
        if(toggleStatsBtn) {
            toggleStatsBtn.addEventListener('click', () => {
                document.getElementById('diagnostics-widget').classList.toggle('active');
            });
        }
        
        const closeStatsBtn = document.getElementById('closeStatsBtn');
        if(closeStatsBtn) {
            closeStatsBtn.addEventListener('click', () => {
                document.getElementById('diagnostics-widget').classList.remove('active');
            });
        }

        const aspectRatioBtn = document.getElementById('aspectRatioBtn');
        if(aspectRatioBtn) {
            let aspectModes = ['contain', 'cover', 'fill'];
            let aspectIcons = ['fa-expand', 'fa-compress', 'fa-arrows-alt-h'];
            let aspectLabels = ['Fit', 'Crop', 'Stretch'];
            let currentAspect = 0;
            
            aspectRatioBtn.addEventListener('click', () => {
                currentAspect = (currentAspect + 1) % aspectModes.length;
                const video = document.getElementById('main-player');
                if (video) video.style.objectFit = aspectModes[currentAspect];
                
                // Update Icon & Text
                aspectRatioBtn.innerHTML = `<i class="fas ${aspectIcons[currentAspect]}"></i> <span class="hide-mobile">${aspectLabels[currentAspect]}</span>`;
            });
        }

        // Search Engine Binding
        const handleSearch = (e) => {
            const term = e.target.value;
            const activeNav = document.querySelector('.nav-item.active') || document.querySelector('.gnav-item.active');
            const currentGroup = activeNav ? (activeNav.getAttribute('data-group') || activeNav.getAttribute('data-nav')) : 'all';
            this.renderChannels(currentGroup, term);
        };

        const searchInputDesk = document.getElementById('searchInputDesktop');
        if(searchInputDesk) searchInputDesk.addEventListener('input', handleSearch);
        
        const searchInputMob = document.getElementById('searchInput');
        if(searchInputMob) searchInputMob.addEventListener('input', handleSearch);

        // Mobile Search Slide Toggle
        const searchToggleBtn = document.getElementById('searchToggleBtn');
        const mobileSearchSlide = document.getElementById('mobileSearchSlide');
        const searchClearBtn = document.getElementById('searchClearBtn');

        if(searchToggleBtn && mobileSearchSlide) {
            searchToggleBtn.addEventListener('click', () => {
                mobileSearchSlide.classList.toggle('open');
                searchToggleBtn.classList.toggle('search-active');
                if (mobileSearchSlide.classList.contains('open') && searchInputMob) {
                    setTimeout(() => searchInputMob.focus(), 300);
                }
            });
        }
        
        if(searchInputMob && searchClearBtn) {
            searchInputMob.addEventListener('input', (e) => {
                searchClearBtn.style.display = e.target.value.length > 0 ? 'block' : 'none';
            });
            searchClearBtn.addEventListener('click', () => {
                searchInputMob.value = '';
                searchClearBtn.style.display = 'none';
                handleSearch({target: {value: ''}});
                searchInputMob.focus();
            });
        }

        // Mobile Bottom Nav Filters
        document.querySelectorAll('.gnav-item').forEach(nav => {
            if(nav.id !== 'openSettingsBtnMobile') {
                nav.addEventListener('click', (e) => {
                    let navCat = e.currentTarget.getAttribute('data-nav');
                    if (navCat === 'all') {
                        const uniqueGroups = [...new Set(this.allChannels.map(c => c.group))].filter(Boolean);
                        if (uniqueGroups.length > 0) navCat = uniqueGroups[0];
                    }
                    this.setActiveGroup(navCat);
                    window.scrollTo({top: 0, behavior: 'smooth'});
                });
            }
        });

        document.addEventListener('keydown', (e) => {
            if (e.key === 'Escape') {
                const playerModal = document.getElementById('player-modal');
                const settingsModal = document.getElementById('settings-modal');
                if (playerModal && playerModal.classList.contains('active')) this.closePlayer();
                if (settingsModal && settingsModal.classList.contains('active')) {
                    settingsModal.classList.remove('active');
                    document.body.style.overflow = '';
                }
            }
            if ((e.ctrlKey || e.metaKey) && e.key === 'k') {
                e.preventDefault();
                const searchInput = document.getElementById('searchInput');
                if(searchInput) searchInput.focus();
            }
        });
    }
};

const I18nEngine = {
    currentLang: 'ku',
    dict: {
        'ku': {
            'cat_title': 'پۆلەکان',
            'all_channels': 'هەموو کەناڵەکان',
            'search_placeholder': 'گەڕان بۆ کەناڵەکان...',
            'search_init': 'گەڕان بکە...',
            'home': 'سەرەکی',
            'movies': 'فیلمەکان',
            'sport': 'وەرزش',
            'settings': 'ڕێکخستنەکان',
            'sys_config': 'ڕێکخستنی سیستەم',
            'engine_theme': 'ڕووکار',
            'theme_desc': 'هەڵبژاردنی ڕووکاری دڵخوازت.',
            'particle_engine': 'بزوێنەری تەنۆچکە',
            'particle_desc': 'تەنۆچکەکانی باکگراوند بکوژێنەوە بۆ پاشەکەوتکردنی پاتری.',
            'language': 'زمان',
            'lang_desc': 'زمانی ڕووکار دیاری بکە.',
            'sys_cache': 'کاشی سیستەم',
            'cache_desc': 'سڕینەوەی داتای کاتی و گەڕاندنەوەی باری ئەپڵیکەیشن.',
            'btn_clear_cache': 'سڕینەوەی کاش',
            'return_grid': 'گەڕانەوە بۆ لیست',
            'stream_telemetry': 'زانیاری پەخش',
            'res': 'وردبینی',
            'bitrate': 'خێرایی',
            'buffer': 'درێژی بەفەر',
            'latency': 'دواکەوتن',
            'engine': 'بزوێنەر',
            'aspect': 'شێوەی پیشاندان',
            'diagnostics': 'پشکنین',
            'similar': 'کەناڵە هاوشێوەکان',
            'install_title': 'دابەزاندنی کۆبانی 4K',
            'install_msg': 'ئەپەکەمان دابەزێنە سەر ئامێرەکەت بۆ ئەزموونێکی خێراتر و شاشە پڕ.',
            'install_btn': 'دابەزاندنی ئەپ',
            'not_now': 'ئێستا نا',
            'hero_subtitle': 'هەر کەناڵێک هەڵبژێرە بۆ دەستپێکردنی بزوێنەری پەخشی ڕاستەوخۆ.'
        },
        'en': {
            'cat_title': 'CATEGORIES',
            'all_channels': 'All Channels',
            'search_placeholder': 'Search channels...',
            'search_init': 'Initialize global search engine...',
            'home': 'Home',
            'movies': 'Movies',
            'sport': 'Sport',
            'settings': 'Settings',
            'sys_config': 'System Configuration',
            'engine_theme': 'Engine Theme',
            'theme_desc': 'Customize the UI color aesthetics.',
            'particle_engine': 'Particle Engine',
            'particle_desc': 'Disable background particles to save battery on mobile.',
            'language': 'Language',
            'lang_desc': 'Set interface language.',
            'sys_cache': 'System Cache',
            'cache_desc': 'Clear temporary data and reset application state.',
            'btn_clear_cache': 'Clear Cache',
            'return_grid': 'Return to Grid',
            'stream_telemetry': 'Stream Telemetry',
            'res': 'Resolution',
            'bitrate': 'Bitrate',
            'buffer': 'Buffer Length',
            'latency': 'Latency',
            'engine': 'Engine',
            'aspect': 'Aspect',
            'diagnostics': 'Diagnostics',
            'similar': 'Similar Channels',
            'install_title': 'Install Kobani 4K',
            'install_msg': 'Install our app on your device for a faster, full-screen native experience.',
            'install_btn': 'Install App',
            'not_now': 'Not Now',
            'hero_subtitle': 'Select any channel to initialize the immersive streaming engine.'
        },
        'ar': {
            'cat_title': 'الفئات',
            'all_channels': 'جميع القنوات',
            'search_placeholder': 'البحث عن القنوات...',
            'search_init': 'بحث...',
            'home': 'الرئيسية',
            'movies': 'أفلام',
            'sport': 'رياضة',
            'settings': 'إعدادات',
            'sys_config': 'إعدادات النظام',
            'engine_theme': 'المظهر',
            'theme_desc': 'تخصيص ألوان الواجهة.',
            'particle_engine': 'المؤثرات',
            'particle_desc': 'إيقاف المؤثرات لتوفير البطارية.',
            'language': 'اللغة',
            'lang_desc': 'تحديد لغة الواجهة.',
            'sys_cache': 'ذاكرة التخزين المؤقت',
            'cache_desc': 'مسح البيانات المؤقتة وإعادة ضبط التطبيق.',
            'btn_clear_cache': 'مسح الذاكرة المؤقتة',
            'return_grid': 'العودة للقائمة',
            'stream_telemetry': 'معلومات البث',
            'res': 'الدقة',
            'bitrate': 'معدل البت',
            'buffer': 'التخزين المؤقت',
            'latency': 'وقت الاستجابة',
            'engine': 'المشغل',
            'aspect': 'أبعاد الشاشة',
            'diagnostics': 'التشخيص',
            'similar': 'قنوات مشابهة',
            'install_title': 'تثبيت Kobani 4K',
            'install_msg': 'قم بتثبيت التطبيق لتجربة أسرع وشاشة كاملة.',
            'install_btn': 'تثبيت',
            'not_now': 'ليس الآن',
            'hero_subtitle': 'اختر أي قناة لبدء المشاهدة.'
        }
    },

    init() {
        this.currentLang = localStorage.getItem('kobani_lang') || 'ku'; // Default to Kurdish
        const langSelector = document.getElementById('langSelector');
        if (langSelector) {
            langSelector.value = this.currentLang;
            langSelector.addEventListener('change', (e) => {
                this.setLanguage(e.target.value);
            });
        }
        this.translateDOM();
    },

    setLanguage(lang) {
        this.currentLang = lang;
        localStorage.setItem('kobani_lang', lang);
        this.translateDOM();
        
        // Also update player UI dynamically if stream is running
        if(AppEngine && AppEngine.currentChannel) {
            AppEngine.updatePlayerUI();
        }
    },

    translateDOM() {
        const texts = this.dict[this.currentLang] || this.dict['en'];
        document.querySelectorAll('[data-i18n]').forEach(el => {
            const key = el.getAttribute('data-i18n');
            if (texts[key]) {
                if (el.tagName === 'INPUT') {
                    el.placeholder = texts[key];
                } else if (el.classList.contains('glitch-text')) {
                    el.innerText = texts[key];
                    el.setAttribute('data-text', texts[key]);
                } else {
                    el.innerText = texts[key];
                }
            }
        });
        
        // Ensure layout stays LTR regardless of language
        document.body.dir = 'ltr';
    },
    
    get(key) {
        const texts = this.dict[this.currentLang] || this.dict['en'];
        return texts[key] || key;
    }
};

const PWAEngine = {
    deferredPrompt: null,

    init() {
        this.bindEvents();
        this.checkInitialState();
    },

    bindEvents() {
        window.addEventListener('beforeinstallprompt', (e) => {
            // Prevent the mini-infobar from appearing on mobile
            e.preventDefault();
            // Stash the event so it can be triggered later.
            this.deferredPrompt = e;
            // Show the custom install prompt
            this.showPrompt();
        });

        window.addEventListener('appinstalled', () => {
            // Log install to analytics
            console.log('PWA was installed');
            this.hidePrompt();
            this.deferredPrompt = null;
        });

        const installBtn = document.getElementById('pwa-install-btn');
        const closeBtn = document.getElementById('pwa-close-btn');

        if (installBtn) {
            installBtn.addEventListener('click', async () => {
                if (this.isIos()) {
                    // It's iOS, just hide prompt (they have to follow manual instructions)
                    this.hidePrompt();
                    return;
                }
                if (!this.deferredPrompt) {
                    this.hidePrompt();
                    return;
                }
                
                // Show the install prompt
                this.deferredPrompt.prompt();
                
                // Wait for the user to respond to the prompt
                const { outcome } = await this.deferredPrompt.userChoice;
                console.log(`User response to the install prompt: ${outcome}`);
                
                // We've used the prompt, and can't use it again, throw it away
                this.deferredPrompt = null;
                this.hidePrompt();
            });
        }

        if (closeBtn) {
            closeBtn.addEventListener('click', () => {
                this.hidePrompt();
                // Optionally save to localStorage that they dismissed it so we don't spam them
                sessionStorage.setItem('kobani_pwa_dismissed', 'true');
            });
        }
    },

    checkInitialState() {
        // If already in standalone (installed) mode, don't show
        if (window.matchMedia('(display-mode: standalone)').matches || window.navigator.standalone === true) {
            return;
        }

        // If they dismissed it this session, don't show
        if (sessionStorage.getItem('kobani_pwa_dismissed') === 'true') {
            return;
        }

        // If it's iOS and not standalone, we can optionally show the manual install instruction
        if (this.isIos() && !window.navigator.standalone) {
            setTimeout(() => {
                this.showIosPrompt();
            }, 3000); // delay 3 seconds
        }
    },

    isIos() {
        const userAgent = window.navigator.userAgent.toLowerCase();
        return /iphone|ipad|ipod/.test(userAgent);
    },

    showPrompt() {
        const promptEl = document.getElementById('pwa-install-prompt');
        if (promptEl) {
            promptEl.classList.remove('hidden');
        }
    },

    showIosPrompt() {
        const promptEl = document.getElementById('pwa-install-prompt');
        const msgEl = document.getElementById('pwa-install-msg');
        if (promptEl && msgEl) {
            msgEl.innerHTML = `To install the app on iOS, tap the <b>Share</b> icon below and select <b>"Add to Home Screen"</b>.`;
            document.getElementById('pwa-install-btn').innerText = "Got it";
            document.getElementById('pwa-close-btn').style.display = "none";
            promptEl.classList.remove('hidden');
        }
    },

    hidePrompt() {
        const promptEl = document.getElementById('pwa-install-prompt');
        if (promptEl) {
            promptEl.classList.add('hidden');
        }
    }
};

const CarouselEngine = {
    currentSlide: 0,
    interval: null,
    slides: [],
    indicators: [],
    track: null,

    init() {
        this.track = document.getElementById('carouselTrack');
        if (!this.track) return;
        
        this.slides = Array.from(document.querySelectorAll('.carousel-slide'));
        const indContainer = document.getElementById('carouselIndicators');
        
        if (indContainer && this.slides.length > 0) {
            indContainer.innerHTML = '';
            this.slides.forEach((_, idx) => {
                const ind = document.createElement('div');
                ind.className = `indicator ${idx === 0 ? 'active' : ''}`;
                ind.addEventListener('click', () => this.goToSlide(idx));
                indContainer.appendChild(ind);
            });
            this.indicators = Array.from(indContainer.querySelectorAll('.indicator'));
        }

        this.startAutoPlay();
        
        // Pause on hover/touch
        const carouselEl = document.getElementById('featured-carousel');
        carouselEl.addEventListener('mouseenter', () => this.stopAutoPlay());
        carouselEl.addEventListener('mouseleave', () => this.startAutoPlay());
        carouselEl.addEventListener('touchstart', () => this.stopAutoPlay());
        carouselEl.addEventListener('touchend', () => this.startAutoPlay());
    },

    goToSlide(index) {
        if (!this.track || this.slides.length === 0) return;
        this.currentSlide = index % this.slides.length;
        
        this.track.style.transform = `translateX(-${this.currentSlide * 100}%)`;
        
        this.indicators.forEach((ind, idx) => {
            ind.classList.toggle('active', idx === this.currentSlide);
        });
    },

    nextSlide() {
        this.goToSlide(this.currentSlide + 1);
    },

    startAutoPlay() {
        this.stopAutoPlay();
        this.interval = setInterval(() => this.nextSlide(), 5000);
    },

    stopAutoPlay() {
        if (this.interval) clearInterval(this.interval);
    }
};

