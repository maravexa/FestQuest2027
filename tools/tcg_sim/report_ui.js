/* Shared report interactions and dependency-free chart primitives. Inlined for file:// use. */
(() => {
  const esc = value => String(value).replace(/[&<>"']/g, char => ({
    '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;'
  })[char]);
  const number = value => Number(value).toLocaleString(undefined, {maximumFractionDigits: 2});
  const label = row => row.label || row.element || '';
  const paint = row => row.background || row.color || '#718096';

  function barRows(rows) {
    const max = Math.max(1, ...rows.map(row => Math.abs(row.value)));
    return rows.map(row => `<div class="chart-row"><span>${esc(label(row))}</span>` +
      `<div class="track"><div class="fill ${row.shadow ? 'shadow-surface' : ''}" ` +
      `style="width:${100 * Math.abs(row.value) / max}%;background:${paint(row)}"></div></div>` +
      `<b>${number(row.value)}</b></div>`).join('');
  }

  function metricTiles(rows) {
    return `<div class="metric-tiles">${rows.map(row => `<div class="metric-tile" ` +
      `style="--metric-color:${paint(row)}"><span>${esc(label(row))}</span><b>${number(row.value)}</b></div>`
    ).join('')}</div>`;
  }

  function intervalPlot(rows) {
    const values = rows.flatMap(row => [row.value, ...(row.ci || [])]).filter(Number.isFinite);
    const low = Math.max(0, Math.floor((Math.min(50, ...values) - 3) / 5) * 5);
    const high = Math.min(100, Math.ceil((Math.max(50, ...values) + 3) / 5) * 5);
    const span = Math.max(1, high - low);
    const position = value => Math.max(0, Math.min(100, 100 * (value - low) / span));
    return `<div class="interval-chart" style="--neutral:${position(50)}%">` +
      rows.map(row => {
        const ci = row.ci || [row.value, row.value];
        const name = row.page ? `<a class="chart-entity-link ${row.shadow ? 'shadow-surface' : ''}" href="${esc(row.page)}" ` +
          `style="background:linear-gradient(#0005,#0005),${paint(row)}">${esc(label(row))}</a>` : esc(label(row));
        return `<div class="interval-row"><span>${name}</span><div class="interval-track">` +
          `<i class="interval-whisker" style="left:${position(ci[0])}%;width:${Math.max(.4, position(ci[1]) - position(ci[0]))}%;background:${paint(row)}"></i>` +
          `<i class="interval-dot ${row.shadow ? 'shadow-surface' : ''}" style="left:${position(row.value)}%;background:${paint(row)}"></i>` +
          `</div><b>${number(row.value)}%</b></div>`;
      }).join('') + `<div class="interval-axis"><span>${low}%</span><span>50% neutral</span><span>${high}%</span></div></div>`;
  }

  function linePlot(rows) {
    const width = 640, height = 220, padX = 34, padTop = 18, padBottom = 42;
    const values = rows.map(row => Number(row.value));
    const dataMin = Math.min(...values), dataMax = Math.max(...values);
    const padding = Math.max(.1, (dataMax - dataMin) * .1);
    const min = Math.max(0, dataMin - padding), max = dataMax + padding, range = max - min || 1;
    const x = index => padX + index * (width - 2 * padX) / Math.max(1, rows.length - 1);
    const y = value => padTop + (max - value) * (height - padTop - padBottom) / range;
    const points = rows.map((row, index) => `${x(index)},${y(row.value)}`).join(' ');
    const color = paint(rows[0]);
    return `<div class="line-chart" style="--line-points:${rows.length};--chart-min-width:max(100%,${Math.max(320, rows.length * 54)}px)"><svg viewBox="0 0 ${width} ${height}" aria-hidden="true" preserveAspectRatio="none">` +
      `<line class="line-axis" x1="${padX}" y1="${height-padBottom}" x2="${width-padX}" y2="${height-padBottom}"></line>` +
      `<polyline class="line-series" points="${points}" style="stroke:${color}"></polyline>` +
      rows.map((row, index) => `<circle cx="${x(index)}" cy="${y(row.value)}" r="4" style="fill:${paint(row)}"></circle>`).join('') +
      `</svg><div class="line-labels">${rows.map(row => `<span><b>${esc(label(row))}</b><small>${number(row.value)}</small></span>`).join('')}</div></div>`;
  }

  function heatmap(rows) {
    const columns = [...new Set(rows.map(row => row.column))];
    const groups = [...new Set(rows.map(row => row.row))];
    const lookup = new Map(rows.map(row => [`${row.row}\u0000${row.column}`, row]));
    const columnPages = new Map(rows.map(row => [row.column, row.columnPage]));
    const groupPages = new Map(rows.map(row => [row.row, row.rowPage]));
    const heading = (name, page) => page ? `<a class="heat-label" href="${esc(page)}">${esc(name)}</a>` : esc(name);
    const cell = row => {
      if (!row) return '<span class="heat-cell heat-empty">—</span>';
      const distance = Math.min(1, Math.abs(row.value - 50) / 25);
      const hue = row.value >= 50 ? 151 : 357;
      const bg = `hsl(${hue} ${45 + 35 * distance}% ${18 + 25 * distance}%)`;
      return `<span class="heat-cell" style="background:${bg}" title="${esc(row.row)} vs ${esc(row.column)}: ${number(row.value)}%">${number(row.value)}%</span>`;
    };
    return `<div class="heatmap-scroll"><div class="heatmap" style="--heat-cols:${columns.length}">` +
      `<span></span>${columns.map(name => `<b>${heading(name, columnPages.get(name))}</b>`).join('')}` +
      groups.map(group => `<b>${heading(group, groupPages.get(group))}</b>${columns.map(column => cell(lookup.get(`${group}\u0000${column}`))).join('')}`).join('') +
      `</div></div><p class="chart-note">Green is above 50%; red is below 50%. Every cell includes its numeric value, so color is not the sole encoding.</p>`;
  }

  function counterplayMatrix(rows) {
    const columns = [...new Set(rows.map(row => row.opponent_guild))];
    const groups = [...new Set(rows.map(row => row.group))];
    const lookup = new Map(rows.map(row => [`${row.deck}\u0000${row.opponent_guild}`, row]));
    const columnMeta = name => rows.find(row => row.opponent_guild === name);
    const badge = (name, row, prefix) => `<a class="counterplay-badge ${row[`${prefix}_shadow`] ? 'shadow-surface' : ''}" ` +
      `href="${esc(row[`${prefix}_page`])}" style="background:${esc(row[`${prefix}_color`])};` +
      `color:${esc(row[`${prefix}_contrast`])}">${esc(name)}</a>`;
    const cell = row => {
      if (!row) return '<span class="counterplay-cell counterplay-empty">—</span>';
      const distance = Math.min(1, Math.abs(row.value - 50) / 30);
      const hue = row.value >= 50 ? 151 : 357;
      const background = `hsl(${hue} ${48 + 32 * distance}% ${18 + 24 * distance}%)`;
      const direction = row.value > 50 ? '▲' : row.value < 50 ? '▼' : '◆';
      return `<span class="counterplay-cell" style="background:${background};--faction:${esc(row.opponent_color)}" ` +
        `title="${esc(`${row.deck} vs ${row.opponent_guild}: ${number(row.value)}% across ${number(row.games)} games`)}">` +
        `<b>${direction} ${number(row.value)}%</b><small>${number(row.games)} games</small></span>`;
    };
    return `<div class="counterplay-scroll"><div class="counterplay-matrix" role="table" ` +
      `aria-label="Deck win rates grouped by guild and split by opponent guild" style="--counterplay-cols:${columns.length}">` +
      `<span class="counterplay-corner">Deck / opponent guild</span>` +
      columns.map(column => badge(column, columnMeta(column), 'opponent')).join('') +
      groups.map(group => {
        const groupRows = rows.filter(row => row.group === group);
        const decks = [...new Set(groupRows.map(row => row.deck))];
        const sample = groupRows[0];
        return `<div class="counterplay-group" style="--faction:${esc(sample.group_color)}">${esc(group)} decks</div>` +
          decks.map(deck => `<a class="counterplay-deck ${sample.group_shadow ? 'shadow-surface' : ''}" ` +
            `href="${esc(groupRows.find(row => row.deck === deck).deck_page)}" style="--faction:${esc(sample.group_color)}">` +
            `${esc(deck.replace(/^EXOTIC - /, ''))}</a>${columns.map(column => cell(lookup.get(`${deck}\u0000${column}`))).join('')}`).join('');
      }).join('') + `</div></div><p class="chart-note">Rows are individual decks clustered by their guild. Columns and cell borders use opponent-guild colors; ▲ green is strong, ▼ red is weak, and every cell shows its win rate and sample size.</p>`;
  }

  function renderChart(chart) {
    const rows = (chart.rows || []).filter(row => Number.isFinite(Number(row.value)));
    if (!rows.length) return '';
    const total = rows.reduce((sum, row) => sum + Math.abs(row.value), 0) || 1;
    const max = Math.max(1, ...rows.map(row => Math.abs(row.value)));
    const description = rows.map(row => `${label(row)} ${number(row.value)}`).join(', ');
    const legend = `<div class="chart-legend">${rows.map(row => `<span><i aria-hidden="true" ` +
      `style="background:${paint(row)}"></i>${esc(label(row))} · ${number(row.value)}</span>`).join('')}</div>`;
    let body;
    if (chart.type === 'interval') body = intervalPlot(rows);
    else if (chart.type === 'line') body = linePlot(rows);
    else if (chart.type === 'metric') body = metricTiles(rows);
    else if (chart.type === 'heatmap') body = heatmap(rows);
    else if (chart.type === 'counterplay') body = counterplayMatrix(rows);
    else if (chart.type === 'donut' && rows.length > 1) {
      let at = 0;
      const stops = rows.map(row => { const start = at; at += 100 * Math.abs(row.value) / total; return `${paint(row)} ${start}% ${at}%`; }).join(',');
      body = `<div class="donut-wrap"><div class="donut" aria-hidden="true" style="background:conic-gradient(${stops})"></div>${legend}</div>`;
    } else if (chart.type === 'histogram') {
      body = `<div class="histogram" aria-hidden="true">${rows.map(row => `<div class="hist-col"><i ` +
        `style="--bar-ratio:${100 * Math.abs(row.value) / max}%;background:${paint(row)}"></i><small>${esc(label(row))}</small></div>`).join('')}</div>`;
    } else if (chart.type === 'stacked' && rows.length > 1) {
      body = `<div class="stacked" aria-hidden="true">${rows.map(row => `<i title="${esc(label(row))}: ${row.value}" ` +
        `style="width:${100 * Math.abs(row.value) / total}%;background:${paint(row)}"></i>`).join('')}</div>${legend}`;
    } else body = barRows(rows);
    return `<div class="chart-block" role="img" aria-label="${esc(`${chart.title}: ${description}`)}"><h4>${esc(chart.title)}</h4>${body}` +
      `<span class="visually-hidden">${esc(description)}</span></div>`;
  }

  function enhanceFullscreen(root = document) {
    root.querySelectorAll('main details').forEach(section => {
      const summary = section.querySelector(':scope > summary');
      if (!summary || summary.querySelector('.section-fullscreen')) return;
      section.classList.add('fullscreen-capable');
      const button = document.createElement('button');
      button.type = 'button';
      button.className = 'section-fullscreen';
      button.setAttribute('aria-label', 'Focus this section fullscreen');
      button.title = 'Focus this section fullscreen';
      button.innerHTML = '<span aria-hidden="true">⛶</span><span class="button-label">Fullscreen</span>';
      button.addEventListener('click', async event => {
        event.preventDefault();
        event.stopPropagation();
        section.open = true;
        try {
          if (document.fullscreenElement === section) await document.exitFullscreen();
          else if (section.requestFullscreen) await section.requestFullscreen();
        } catch (error) {
          console.warn('Fullscreen request was unavailable', error);
        }
      });
      summary.append(button);
    });
  }

  document.addEventListener('fullscreenchange', () => {
    document.querySelectorAll('.section-fullscreen').forEach(button => {
      const active = document.fullscreenElement === button.closest('details');
      button.setAttribute('aria-pressed', String(active));
      button.title = active ? 'Exit fullscreen' : 'Focus this section fullscreen';
      button.querySelector('.button-label').textContent = active ? 'Exit' : 'Fullscreen';
    });
  });

  function elementPips(ability) {
    const pips = ability.proc_pips || [];
    const chance = ability.proc_chance || 0;
    const bonus = ability.elemental_chance_bonus || 0;
    if (!pips.length && !bonus) return '';
    const dots = pips.map(fill => `<span class="element-chance-pip" aria-hidden="true" style="--pip-fill:${Number(fill)}%"></span>`).join('');
    return `<p class="element-chance" style="color:${esc(ability.element_color || '#fff')}">${dots}${chance ? ` ${number(chance)}% elemental chance` : ''}${bonus ? ` +${number(bonus)}% elemental chance` : ''}</p>`;
  }
  window.ReportUI = {renderChart, enhanceFullscreen, elementPips};
  addEventListener('DOMContentLoaded', () => enhanceFullscreen());
})();
