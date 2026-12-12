// NotchGroove Light-Mode Interactive Showcase & Scroll 3D Motion

const nav = document.getElementById('nav');
if (nav) {
  const onScroll = () => nav.classList.toggle('scrolled', window.scrollY > 8);
  window.addEventListener('scroll', onScroll, { passive: true });
  onScroll();
}

// Smooth intersection reveal
const revealables = document.querySelectorAll('.reveal');
if ('IntersectionObserver' in window) {
  const io = new IntersectionObserver((entries) => {
    for (const entry of entries) {
      if (entry.isIntersecting) {
        entry.target.classList.add('in');
        io.unobserve(entry.target);
      }
    }
  }, { rootMargin: '0px 0px -10% 0px', threshold: 0.08 });
  revealables.forEach((el) => io.observe(el));
} else {
  revealables.forEach((el) => el.classList.add('in'));
}

// 3D MacBook scroll zoom & gentle pointer parallax
const macStage = document.getElementById('mac-stage');
const prefersReducedMotion = window.matchMedia('(prefers-reduced-motion: reduce)').matches;
if (macStage && !prefersReducedMotion) {
  let scrollScale = 1;
  let tiltX = 2.5;
  let tiltY = 0;

  const applyTransform = () => {
    macStage.style.setProperty('--tiltX', `${tiltX.toFixed(2)}deg`);
    macStage.style.setProperty('--tiltY', `${tiltY.toFixed(2)}deg`);
    macStage.style.setProperty('--zoomScale', scrollScale.toFixed(3));
  };

  window.addEventListener('scroll', () => {
    const rect = macStage.getBoundingClientRect();
    const vh = window.innerHeight || 800;
    const progress = Math.max(-1, Math.min(1, (vh * 0.45 - rect.top) / vh));
    scrollScale = 1 - Math.abs(progress) * 0.035;
    applyTransform();
  }, { passive: true });

  macStage.addEventListener('pointermove', (e) => {
    const r = macStage.getBoundingClientRect();
    const nx = ((e.clientX - r.left) / r.width - 0.5) * 2;
    const ny = ((e.clientY - r.top) / r.height - 0.5) * 2;
    tiltX = -ny * 3.2;
    tiltY = nx * 4.0;
    applyTransform();
  });

  macStage.addEventListener('pointerleave', () => {
    tiltX = 2.5;
    tiltY = 0;
    applyTransform();
  });
}

// Interactive Hero MacBook screen switcher (Island / Lock / Desktop / Lyrics)
const screenBtns = document.querySelectorAll('[data-screen-tab]');
const screenPanes = document.querySelectorAll('[data-screen-pane]');
const simIsland = document.getElementById('sim-island');
const glassToggle = document.getElementById('island-glass-toggle');

if (screenBtns.length) {
  screenBtns.forEach((btn) => {
    btn.addEventListener('click', () => {
      const target = btn.dataset.screenTab;
      screenBtns.forEach((b) => {
        const active = b.dataset.screenTab === target;
        b.classList.toggle('active', active);
        b.setAttribute('aria-pressed', String(active));
      });
      screenPanes.forEach((p) => p.classList.toggle('active', p.dataset.screenPane === target));
      if (simIsland) {
        simIsland.classList.toggle('open', target === 'island');
      }
    });
  });
}

if (simIsland) {
  simIsland.addEventListener('click', () => {
    simIsland.classList.toggle('open');
  });
}

if (glassToggle && simIsland) {
  glassToggle.addEventListener('click', () => {
    const isGlass = simIsland.classList.toggle('glass-mode');
    glassToggle.textContent = isGlass ? 'Island Look: Liquid Glass' : 'Island Look: Matte Black';
  });
}

// Progress ticker inside Hero Notch Island
const islandBar = document.querySelector('.sim-bar > i');
if (islandBar) {
  let p = 32;
  setInterval(() => {
    p = p >= 100 ? 8 : p + 0.4;
    islandBar.style.width = `${p}%`;
  }, 150);
}

// Interactive Lyrics Style Switcher (#words)
const lyricButtons = document.querySelectorAll('[data-lyric-style]');
const lyricViews = document.querySelectorAll('[data-lyric-view]');
if (lyricButtons.length) {
  lyricButtons.forEach((btn) => {
    btn.addEventListener('click', () => {
      const target = btn.dataset.lyricStyle;
      lyricButtons.forEach((b) => b.classList.toggle('active', b.dataset.lyricStyle === target));
      lyricViews.forEach((v) => {
        v.style.display = v.dataset.lyricView === target ? 'flex' : 'none';
      });
    });
  });
}

// Interactive Beat Glow Mode Preview (#meet)
const glowBtns = document.querySelectorAll('[data-glow-btn]');
const glowPreview = document.getElementById('glow-preview');
const glowCaption = document.getElementById('glow-caption');
const glowDescriptions = {
  rim: 'Screen Rim · Travelling light around all 4 edges',
  edges: 'Edges · Top & bottom counter-sweeping glow',
  corners: 'Corners · Soft radial blooms in all 4 corners',
  sides: 'Sides · Volumetric glow sweeping down both sides',
  island: 'Island Rim · Beat-reactive halo hugging the Notch Island'
};
if (glowBtns.length && glowPreview) {
  glowBtns.forEach((btn) => {
    btn.addEventListener('click', () => {
      const mode = btn.dataset.glowBtn;
      glowBtns.forEach((b) => b.classList.toggle('active', b.dataset.glowBtn === mode));
      glowPreview.dataset.mode = mode;
      if (glowCaption && glowDescriptions[mode]) {
        glowCaption.textContent = glowDescriptions[mode];
      }
    });
  });
}
