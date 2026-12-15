import assert from 'node:assert/strict';
import { Buffer } from 'node:buffer';
import { execFileSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { GIS_SRC, HYDRO_SRC, REGIONS, loadGeoPolys } from '../asset-pipeline/bake-admin-contours.mjs';
import { parseGrid20k, parseLGAB, parseLGHS, encodeLGHS, makeProjector, readSwiftScenarios, bakeDensity } from '../asset-pipeline/bake-expansion-gis.mjs';

const resources = fileURLToPath(new URL('../ios-native/Resources/', import.meta.url));
const atlas = path.join(resources, 'HistoricalAtlas');
const grid = parseGrid20k(fs.readFileSync(path.join(resources, 'World/grid20k.bin')));
const basePath = path.join(atlas, 'basemaps.bin');
const scenarioPath = path.join(atlas, 'scenarios_gis.bin');
const legacy = parseLGHS(fs.readFileSync(scenarioPath));
const scenarios = new Map(readSwiftScenarios().map(spec => [spec.id, spec]));
const digest = bytes => createHash('sha256').update(bytes).digest('hex');
const within = (region, lon, lat) => lon >= region.lonMin && lon <= region.lonMax && lat >= region.latMin && lat <= region.latMax;
const clamp = (value, low, high) => Math.max(low, Math.min(high, value));
const epochs = { china_1931: 1930, china_1937: 1938, ww2_eve_1936: 1938, ww2_europe_1939: 1938,
  barbarossa_1941: 1938, ww2_asia_1941: 1945, pacific_1941: 1945, coldwar_1950: 1960, modern_2025: 2010 };
const outsideTheatre = {
  china_1931: 'AF PH', china_1937: 'AF BT NP PH TH', ww2_asia_1941: 'BT MO NP', pacific_1941: 'BT MO NP',
  ww2_eve_1936: 'AL DZ IQ IR MA SY TN', ww2_europe_1939: 'DZ IQ IR MA SY TN', barbarossa_1941: 'IQ IR SY',
  coldwar_1950: 'AF AO BI CD EH ER ET GL GS GW IL LR LY MM MU MZ NC RW SO SY TH TW', modern_2025: 'GL GS MU',
};

function polygonIndex(filename, tag = () => true) {
  const stripes = new Map();
  const stripe = latitude => Math.floor(latitude * 4);
  for (const { bb, poly, value } of loadGeoPolys(filename, props => ({ value: tag(props) }))) {
    const start = stripe(bb[2]);
    const rows = Array.from({ length: stripe(bb[3]) - start + 1 }, () => []);
    for (const ring of poly) {
      let [prevLon, prevLat] = ring.at(-1);
      for (const [lon, lat] of ring) {
        if (lat !== prevLat) {
          const slope = (lon - prevLon) / (lat - prevLat);
          const min = Math.min(lat, prevLat), max = Math.max(lat, prevLat);
          for (let row = stripe(min); row <= stripe(max); row++) {
            rows[row - start]?.push(min, max, prevLon - prevLat * slope, slope);
          }
        }
        prevLon = lon;
        prevLat = lat;
      }
    }
    rows.forEach((edges, offset) => {
      if (!edges.length) return;
      const key = start + offset;
      if (!stripes.has(key)) stripes.set(key, []);
      stripes.get(key).push({ bb, value, edges });
    });
  }
  return (lon, lat) => {
    for (const { bb, value, edges } of stripes.get(stripe(lat)) ?? []) {
      if (lon < bb[0] || lon > bb[1] || lat < bb[2] || lat > bb[3]) continue;
      let inside = false;
      for (let offset = 0; offset < edges.length; offset += 4) {
        if (lat >= edges[offset] && lat < edges[offset + 1] && lon < edges[offset + 2] + lat * edges[offset + 3]) inside = !inside;
      }
      if (inside) return value;
    }
    return undefined;
  };
}

function reliefTile(west, east, south, north, step, sha) {
  const query = `altitude[${(south + 90) * 60}:${step}:${(north + 90) * 60}][${(west + 180) * 60}:${step}:${(east + 180) * 60}]`;
  const url = `https://coastwatch.pfeg.noaa.gov/erddap/griddap/etopo180.dods?${encodeURIComponent(query)}`;
  const data = process.env.LGJ_ETOPO_DIR ? fs.readFileSync(path.join(process.env.LGJ_ETOPO_DIR, `etopo180-${step}.dods`))
    : execFileSync(process.platform === 'win32' ? 'curl.exe' : 'curl', ['--compressed', '--max-time', '90', '--retry', '2', '-fsSL', url], { maxBuffer: 18000000 });
  const body = data.subarray(data.indexOf('Data:\n') + 6);
  assert.equal(digest(body), sha, `Unexpected NOAA ETOPO1 response: ${url}`);
  const cols = (east - west) * 60 / step + 1, rows = (north - south) * 60 / step + 1;
  assert.equal(body.readUInt32BE(0), rows * cols);
  assert.equal(body.readUInt32BE(4), rows * cols);
  return (lon, lat, footprint) => {
    const column = Math.round((lon - west) * 60 / step), row = Math.round((lat - south) * 60 / step);
    const radius = Math.min(4, Math.max(1, Math.round(footprint * 30 / step)));
    const meters = body.readInt32BE(8 + 4 * (row * cols + column));
    let low = Infinity, high = 0, sum = 0, count = 0;
    for (let across = column - radius; across <= column + radius; across++) {
      for (let down = row - radius; down <= row + radius; down++) {
        const elevation = body.readInt32BE(8 + 4 * (down * cols + across));
        if (elevation < 0) continue;
        low = Math.min(low, elevation);
        high = Math.max(high, elevation);
        sum += elevation;
        count++;
      }
    }
    return { meters, mean: count ? sum / count : 0, relief: count ? high - low : 0 };
  };
}

function nearest(project, lon, lat, accepts = () => true) {
  const point = project(lon, lat);
  let best = Infinity, result = -1;
  for (let cell = 0; cell < grid.n; cell++) {
    const distance = (grid.px[cell] - point.x) ** 2 + (grid.py[cell] - point.y) ** 2;
    if (distance < best && accepts(cell)) { best = distance; result = cell; }
  }
  return result;
}

const landmarks = [[121.55, 23.98], [110.3, 19.2], [135.7, 34.99], [130.7, 32.8], [133.48, 33.83], [142, 43],
  [-1.3, 52], [-8, 53], [14.1, 37.55], [9.1, 42.18], [9, 40], [24.88, 35.22], [100.5, -0.8], [110.34, -7.5],
  [114, 1], [121.1, 15.3], [120.4, -1.4], [143, -5], [-78.2, 21.9], [47.4, -18.8], [144.8, 13.48],
  [103.82, 1.35], [113.54, 22.2], [114.16, 22.29], [121.474, 31.23], [139.692, 35.69], [20.51, 54.71],
  [12.33, 45.44], [126.53, 33.49], [128.88, 37.75], [126.38, 34.81], [126.7, 37.46]];

function terrain() {
  const global = reliefTile(-169, 177, -56, 73, 12, 'a4ffaa50df5f3a8df28e0cedfa22aabf70b0fc384c3022ef2281ccd7a5ccf57c');
  const regional = reliefTile(-12, 151, -10, 69, 6, '2a331f8a99d8719c8feac84ccb970b90213f37a644f06587a364580658375fbd');
  const japan = reliefTile(128, 144, 30, 43, 2, 'a67e79a9ec15bb30d0faf09bdb731c6d7308f4da84ef402a1b2e8b5dc0aa946f');
  const layer = name => path.join(HYDRO_SRC, `ne_10m_${name}.geojson`);
  const land = polygonIndex(layer('land')), lakes = polygonIndex(layer('lakes'), props => props.featurecla !== 'Reservoir');
  const shelves = ['I_2000', 'J_1000', 'K_200', 'L_0'].map(name => polygonIndex(layer(`bathymetry_${name}`)));
  const peaks = JSON.parse(fs.readFileSync(layer('geography_regions_elevation_points'))).features;
  const admin = polygonIndex(path.join(GIS_SRC, 'ne_10m_admin_1.geojson'), props => ({
    iso: props.adm0_a3 === 'SOL' ? 'SO' : props.iso_a2, code: props.iso_3166_2,
  }));
  const prefecture = polygonIndex(path.join(GIS_SRC, 'cn_prefectures.json'), props => Number(props.adcode));
  const regions = new Map();
  for (const region of REGIONS) {
    const project = makeProjector(region, grid.width, grid.height);
    const detail = region.name === 'japan_detail';
    const sample = detail ? japan : region.name === 'world' ? global : regional;
    const step = Math.sqrt(grid.width * grid.height / grid.n) / (project(0, 0).y - project(0, 1).y);
    const heights = new Uint8Array(grid.n);
    const points = Array.from({ length: grid.n }, (_, cell) => project.unproject(grid.px[cell], grid.py[cell]));
    const dry = (lon, lat) => land(lon, lat) && !lakes(lon, lat);
    const ports = [...landmarks];
    const settlements = new Map();
    const protectedLand = new Set();
    const reliefScale = { japan_detail: 19, europe: 31, mediterranean: 23, huaxia: 44, china: 51, east_asia_japan: 60, world: 58 };
    for (const spec of scenarios.values()) {
      if (spec.region !== region.name) continue;
      for (const nation of spec.nations) {
        ports.push([nation.capLon, nation.capLat]);
        if (epochs[spec.id]) for (const anchor of nation.anchors) ports.push([anchor.lon, anchor.lat]);
      }
    }
    for (const [lon, lat] of ports) {
      if (!within(region, lon, lat)) continue;
      const cell = nearest(project, lon, lat);
      const site = points[cell];
      protectedLand.add(cell);
      if (region.name === 'world' && dry(lon, lat) && !settlements.has(cell)) settlements.set(cell, sample(lon, lat, 0.2));
      if (!within(region, site.lon, site.lat) || dry(site.lon, site.lat)) continue;
      const offsets = [0, 0.025, -0.025, 0.06, -0.06];
      const coast = offsets.flatMap(east => offsets.map(north => ({ lon: lon + east, lat: lat + north })))
        .find(point => within(region, point.lon, point.lat) && dry(point.lon, point.lat) && nearest(project, point.lon, point.lat) === cell);
      if (coast) points[cell] = coast;
    }
    const surveyed = new Map();
    for (const { properties, geometry } of peaks) {
      const [lon, lat] = geometry.coordinates;
      if (!within(region, lon, lat) || properties.elevation < 1800) continue;
      const cell = nearest(project, lon, lat);
      surveyed.set(cell, Math.max(surveyed.get(cell) ?? 0, properties.elevation));
    }
    for (const [cell, site] of points.entries()) {
      const { lon, lat } = site;
      if (!within(region, lon, lat)) continue;
      const { meters, mean, relief } = settlements.get(cell) ?? sample(lon, lat, step);
      if (!dry(lon, lat)) {
        const level = shelves.findIndex(contains => contains(lon, lat));
        heights[cell] = lakes(lon, lat) ? 16 : level === 0 ? clamp(Math.round(7 + meters / 900), 0, 5)
          : level === 1 ? 7 : level === 2 ? 12 : level === 3 ? 16 + clamp(Math.round(meters / 75 + 3), 0, 3) : 18;
        continue;
      }
      Object.assign(site, admin(lon, lat));
      site.pref = Math.floor((prefecture(lon, lat) ?? 0) / 100);
      site.prov = Math.floor(site.pref / 100);
      const elevation = Math.max(0, 0.65 * meters + 0.35 * mean);
      const rise = Math.min(10, elevation / 40);
      const uplift = Math.max(0, elevation - 400) / (region.name === 'mediterranean' ? 38 : 65);
      const ruggedness = Math.min(43, relief / reliefScale[region.name]) * Math.min(1, elevation / 450);
      const peak = surveyed.get(cell) ?? 0;
      heights[cell] = Math.round(Math.min(95, Math.max(22 + rise + uplift + ruggedness, peak ? 60 + peak / 135 : 0)));
    }
    const neighbors = cell => grid.adj.subarray(grid.starts[cell], grid.starts[cell + 1]);
    function landFraction(cell) {
      let dryArea = 0, area = 0;
      for (let across = -7; across <= 7; across++) {
        for (let down = -7; down <= 7; down++) {
          const east = grid.px[cell] + across, south = grid.py[cell] + down;
          if (neighbors(cell).some(other => (grid.px[other] - east) ** 2 + (grid.py[other] - south) ** 2 < across ** 2 + down ** 2)) continue;
          const { lon, lat } = project.unproject(east, south);
          if (dry(lon, lat)) dryArea++;
          area++;
        }
      }
      return dryArea / area;
    }
    for (const [cell, site] of points.entries()) {
      if (heights[cell] >= 20 || !within(region, site.lon, site.lat) || lakes(site.lon, site.lat) || !neighbors(cell).every(other => heights[other] >= 20)) continue;
      const inlets = [...neighbors(cell)].filter(other => !protectedLand.has(other) && neighbors(other).some(next => next !== cell && heights[next] < 20));
      const fringe = inlets.map(other => ({ other, coverage: landFraction(other) })).sort((first, second) => first.coverage - second.coverage)[0];
      if (fringe && fringe.coverage < 0.2) heights[fringe.other] = 18;
    }
    const ground = heights.filter(value => value >= 20), mountains = ground.filter(value => value >= 65).length;
    console.log(`${region.name}: ${mountains}/${ground.length} ${(mountains * 100 / ground.length).toFixed(3)}% alpine, max=${Math.max(...ground)}`);
    regions.set(region.name, { ...region, project, heights, points, admin });
  }
  return regions;
}

function encodeBasemaps(regions) {
  const header = Buffer.alloc(16);
  header.write('LGAB');
  header.writeUInt32LE(1, 4);
  header.writeUInt32LE(regions.size, 8);
  header.writeUInt32LE(grid.n, 12);
  const buffers = [header];
  for (const { name, lonMin, lonMax, latMin, latMax, pad, heights } of regions.values()) {
    const metadata = Buffer.alloc(40);
    [lonMin, lonMax, latMin, latMax, pad].forEach((value, index) => metadata.writeDoubleLE(value, index * 8));
    buffers.push(Buffer.from([name.length]), Buffer.from(name), metadata, heights);
  }
  return Buffer.concat(buffers);
}

function groups(mapping) {
  const index = new Map();
  for (const [owner, keys] of Object.entries(mapping)) {
    for (const key of keys.split('|')) {
      assert(!index.has(key), `Duplicate political mapping for ${key}`);
      index.set(key, owner);
    }
  }
  return index;
}

const europe = groups({
  germany: 'Germany|DE|AT|CZ', uk: 'United Kingdom|GB|JE|GG|IM|GI|CY|MT', ussr: 'USSR|RU|BY|UA|GE|AM|AZ',
  italy: 'Italy|IT|Albania|AL|SM|VA', poland: 'Poland|PL', france: 'France|FR|MC', portugal: 'Portugal|PT',
  spain: 'Spain|ES|AD', norway: 'Norway|NO', sweden: 'Sweden|SE', denmark: 'Denmark|DK|FO', finland: 'Finland|FI|AX',
  greece: 'Greece|GR', ireland: 'Ireland|IE', belgium: 'Belgium|BE', netherlands: 'Netherlands|NL',
  switzerland: 'Switzerland|CH|LI', luxembourg: 'Luxembourg|LU', hungary: 'Hungary|HU', slovakia: 'Czechoslovakia|SK',
  yugoslavia: 'Yugoslavia|RS|HR|BA|SI|ME|MK|XK', bulgaria: 'Bulgaria|BG', romania: 'Romania|RO|MD',
  turkey: 'Turkey|TR', estonia: 'Estonia|EE', latvia: 'Latvia|LV', lithuania: 'Lithuania|LT',
});

function europeOwner(spec, { lon, lat, iso, code }, historic) {
  let owner = europe.get(historic) ?? europe.get(iso);
  if (iso === 'TR') owner = 'turkey';
  if (iso === 'RU' && code === 'RU-KGD') owner = 'germany';
  if (spec.id === 'ww2_eve_1936') {
    if (iso === 'AT') return 'austria';
    if (iso === 'CZ' || iso === 'SK' || code === 'UA-21' || historic === 'Czechoslovakia') return 'czechoslovakia';
    if (iso === 'AL') return null;
    return owner;
  }
  if (iso === 'CZ') owner = 'germany';
  if (iso === 'LT' && lon < 21.65 && lat < 55.92) owner = 'germany';
  if (code === 'UA-21') owner = 'hungary';
  if (spec.id !== 'barbarossa_1941') return owner;
  if (['DZ', 'MA', 'TN'].includes(iso)) return 'french_africa_1941';
  if (['spain','portugal','sweden','switzerland','turkey','ireland'].includes(owner)) return `${owner}_1941`;
  if (['netherlands','denmark','belgium','norway','luxembourg'].includes(owner)) return 'germany';
  if (['lithuania','estonia','latvia'].includes(owner) || iso === 'MD' || iso === 'RU' && owner === 'finland') return 'ussr';
  if (owner === 'poland') return iso === 'BY' || iso === 'UA' || iso === 'LT' || lon > 22 && lat > 52.55 ? 'ussr' : 'germany';
  if (owner === 'france') {
    const line = [[-1.6, 43.2], [-0.4, 44.7], [0.45, 46.7], [2.0, 47.2], [3.2, 46.6], [4.7, 46.8], [6.7, 46.4]];
    const segment = line.findIndex(([east]) => east > lon);
    if (segment <= 0) return lon > 6.7 && lat < 46.4 ? 'vichy_france' : 'germany';
    const [west, south] = line[segment - 1], [east, north] = line[segment];
    return lat < south + (lon - west) * (north - south) / (east - west) ? 'vichy_france' : 'germany';
  }
  if (iso === 'RO' && ['RO-CJ','RO-SM','RO-MM','RO-BN','RO-SJ','RO-HR','RO-CV','RO-MS','RO-BH'].includes(code)) return 'hungary';
  if (iso === 'BG') return 'bulgaria';
  if (owner === 'yugoslavia' || owner === 'greece') {
    if (iso === 'HR' || iso === 'BA') return 'croatia';
    if (iso === 'MK' || iso === 'GR' && lon > 24 && lat > 40.75) return 'bulgaria';
    if (iso === 'GR' && (lat < 35.7 || lon > 23 && lon < 24.2 && lat > 37.6)) return 'germany';
    return iso === 'RS' || iso === 'SI' && lat > 46.1 ? 'germany' : 'italy';
  }
  return owner;
}

const asia = groups({
  japan: 'Empire of Japan|Japan (USA)|Korea (USSR)|Korea (USA)|Taiwan|TW|KR|KP|JP',
  ussr_fe: 'USSR|White Russia|Far Eastern SSR|RU|KZ|KG|UZ|TJ', mongolia: 'Mongolia|MN',
  indochina: 'Annam|Tonkin|Cochin China|French Indo-China|Cambodia|Laos|VN|KH|LA',
  uk_india: 'British Raj|India|Bangladesh|IN|BD|PK', uk_burma: 'Burma|MM', thailand: 'Thailand|Siam|TH',
  uk_malaya: 'Malaysia|MY|SG|BN', philippines: 'Philippines|PH', dutch_ei: 'Dutch East Indies|Indonesia|Dutch Guinea|ID',
  australia_ng: 'Papua New Guinea|PG', usa_pacific: 'Guam|GU|PW|MP|FM',
});
const pacific = { ussr_fe: 'ussr_east_1941', mongolia: 'ussr_east_1941', uk_india: 'india_uk', uk_burma: 'burma_uk',
  usa_pacific: 'usa', philippines: 'usa', thailand: 'thailand_1941', indochina: 'indochina_1941', uk_malaya: 'malaya_uk',
  manchukuo: 'manchukuo_1941', yanan: 'cpc_1941', tibet: 'tibet_1941' };
const japanOccupation = new Set([1301,1302,1303,1304,1305,1306,1307,1309,1310,1311,1401,1402,1403,1404,1407,1408,1409,1410,
  1501,1502,1509,3101,3201,3202,3203,3204,3205,3206,3207,3208,3209,3210,3211,3212,3213,3301,3304,3305,3306,3309,
  3401,3402,3403,3405,3406,3411,3413,3601,3604,3701,3702,3703,3704,3705,3706,3707,3708,3709,3710,3713,3714,3715,3716,
  4102,4105,4106,4107,4109,4201,4202,4205,4207,4209,4210,4211,4306,4401,4406,4407,4420]);

function chinaOwner(spec, { prov, pref, lon, lat, code }, historic) {
  const early = spec.id === 'china_1931', invasion = spec.id === 'china_1937';
  const northeast = [21,22,23].includes(prov) || [1504,1505,1507,1522,1308].includes(pref)
    || !prov && (historic === 'Manchuria' || ['CN-HL','CN-JL','CN-LN'].includes(code));
  if (lon > 121.05 && lon < 122.33 && lat > 38.5 && lat < 39.4) return 'japan';
  if (northeast) return early ? 'northeast' : 'manchukuo';
  if (prov === 54 || !prov && historic === 'Tibet') return early || invasion || spec.id === 'pacific_1941' ? 'tibet' : 'roc';
  if (early || invasion) {
    if (prov === 65 || historic === 'Xinjiang') return 'xinjiang';
    if ([62,63,64].includes(prov)) return 'ma_clique';
    if (prov === 53) return 'yunnan';
    if (prov === 50 || prov === 51 || early && prov === 52) return 'sichuan';
    if (prov === 45 || early && [44,46].includes(prov)) return 'guangxi';
    if (early && ([11,12,13].includes(prov) || pref === 1525)) return 'northeast';
    if (early && [3607,3608,3508,3504].includes(pref) && lon > 114.45 && lon < 116.95 && lat > 25 && lat < 27.45) return 'cpc';
    if (invasion && [1302,1303].includes(pref)) return 'japan';
    if (invasion && [1307,1525,1509].includes(pref)) return 'mengjiang';
    if (invasion && prov === 37) return 'shandong';
    if (prov === 14 || prov === 15) return 'shanxi';
  }
  if (!early && [6106,6108,6210].includes(pref) && lat < 38.5) return invasion ? 'cpc' : 'yanan';
  if (!early && !invasion && ([11,12,31,46].includes(prov) || japanOccupation.has(pref)
    || [3502,4405,4404,4403].includes(pref) || pref === 1525 || prov === 13 && lon > 116)) return 'japan';
  return 'roc';
}

function asiaOwner(spec, site, historic) {
  const { iso, prov, lon, lat } = site;
  const late = spec.region === 'east_asia_japan';
  let owner = asia.get(historic) ?? asia.get(iso);
  if (iso === 'CN' || (!iso && (prov || ['China','Chinese warlords','Chinese Warlords','Tibet','Xinjiang','Manchuria'].includes(historic)))) {
    owner = chinaOwner(spec, site, historic);
  } else if (iso === 'HK' || prov === 81) owner = late ? 'uk_burma' : 'uk_hk';
  else if (iso === 'MO' || prov === 82) owner = 'portugal_macau';
  else if (iso === 'TW' || prov === 71 || iso === 'KR' || iso === 'KP' || iso === 'JP') owner = 'japan';
  else if (iso === 'RU' && lon > 141 && lat < 50 && lon < 146) owner = 'japan';
  else if (iso === 'MN') owner = 'mongolia';
  else if (iso === 'RU') owner = 'ussr_fe';
  if (!late && (owner === 'uk_burma' || iso === 'MM')) owner = 'uk_india';
  if (spec.id === 'china_1931') {
    if (['NP', 'BT', 'HK', 'MO'].includes(iso)) return 'uk_india';
    if (iso === 'TH') return 'indochina';
  }
  if (late && lon > 144 && lon < 146 && lat > 12.6 && lat < 14.1) owner = 'usa_pacific';
  if (spec.id === 'pacific_1941') return pacific[owner] ?? owner;
  if (spec.id === 'ww2_asia_1941') {
    if (owner === 'uk_india') return 'uk_burma';
    if (owner === 'australia_ng') return 'usa_pacific';
  }
  return owner;
}

const modern = groups({
  china: 'China|CN|TW|HK|MO|Taiwan', usa: 'United States|US|PR|GU', russia: 'Russia|RU|BY|KZ|KG|TM|UZ|TJ|MN|AM|AZ|GE',
  eu: 'France|Germany|Italy|Spain|FR|DE|ES|PT|IT|BE|NL|LU|AT|DK|SE|NO|FI|IS|CH|LI|GR|IE|HR|SI|BA|RS|ME|AL|MK|CY|MT',
  uk: 'United Kingdom|GB', india: 'India|IN|NP|BT|LK|BD', japan: 'Japan|JP', south_korea: 'KR|KP',
  brazil: 'Brazil|BR|GY|SR', canada: 'Canada|CA', australia: 'Australia|AU|NZ|PG|NC|FJ|SB|VU', turkey: 'Turkey|TR',
  saudi: 'Saudi Arabia|SA|AE|OM|YE|QA|KW|BH|JO', iran: 'Iran|IR|IQ|SY|LB', israel: 'Israel|IL|PS',
  egypt_2025: 'Egypt|EG|LY|TN|DZ|MA|EH|SD', south_africa: 'South Africa|ZA|LS|SZ|NA|BW|AO|ZM|ZW|MW|MZ|MG',
  nigeria: 'Nigeria|NG|ET|KE|TZ|SS|UG|SO|RW|BI|ER|DJ|CD|CG|GA|CM|TD|CF|GQ|ML|MR|NE|SN|GM|GW|GN|SL|LR|CI|BF|GH|TG|BJ',
  indonesia: 'Indonesia|ID|MY|SG|PH|BN|TL', vietnam: 'Vietnam|VN|TH|LA|KH|MM', pakistan: 'Pakistan|PK|AF',
  mexico_2025: 'Mexico|MX|GT|HN|BZ|SV|CR|NI|PA|CU|HT|DO|JM|BS', argentina_2025: 'Argentina|AR|CL|PE|CO|EC|VE|BO|PY|UY',
  ukraine: 'Ukraine|UA|MD', poland: 'Poland|PL|CZ|SK|RO|BG|HU|EE|LT|LV',
});
const cold = groups({
  usa: 'United States|US|PH|PR|GU', ussr: 'USSR|RU|UA|BY|MD|LV|LT|EE|AM|AZ|GE|KZ|TM|TJ|KG|UZ|MN', prc: 'China|CN|Tibet',
  uk: 'United Kingdom|GB|BS|KE|UG|TZ|ZM|ZW|MW|NG|GH|SL|GM|MY|SG|BN|HK|JO|CY|QA|OM|AE|BH|KW|YE|BW|LS|SZ',
  france: 'France|FR|MA|DZ|TN|NE|TD|BF|ML|CI|BJ|GN|SN|MR|CM|GA|CG|CF|MG|DJ|TG',
  west_europe: 'West Germany|DE|IE|IS|FI|SE|NO|DK|NL|BE|LU|AT|CH|LI|PT|GR', warsaw_east: 'Poland|PL|CZ|SK|HU|BG|RO|AL',
  india: 'India|IN|NP|BT|LK', japan: 'Japan|JP', yugo_mideast: 'Yugoslavia|HR|RS|SI|BA|MK|ME|XK',
  latam: 'Brazil|BR|CO|VE|EC|GY|SR|UY|PY|BO|CU|HT|DO|CR|PA|NI|HN|SV|GT', australia: 'Australia|AU|NZ|PG',
  canada: 'Canada|CA', mexico: 'Mexico|MX', italy: 'Italy|IT', spain: 'Spain|ES', turkey: 'Turkey|TR', egypt: 'Egypt|EG|SD|SS',
  iran: 'Iran|IR', saudi: 'Saudi Arabia|SA|IQ', pakistan: 'Pakistan|PK|BD', indonesia: 'Indonesia|ID', korea_north: 'KP',
  korea_south: 'KR', vietnam: 'Vietnam|VN|LA|KH', argentina: 'Argentina|AR|CL|PE', south_africa: 'South Africa|ZA|NA', east_germany: 'East Germany',
});

function worldOwner(spec, { iso }, historic) {
  const table = spec.id === 'coldwar_1950' ? cold : modern;
  return table.get(historic) ?? table.get(iso);
}

function coastalAdmin(region, point) {
  const longitudeScale = Math.cos(point.lat * Math.PI / 180);
  for (const radius of [0.005, 0.015, 0.035, 0.08, 0.15, 0.2, 0.3, 0.4]) {
    const hits = new Map();
    for (let direction = 0; direction < 24; direction++) {
      const angle = direction * Math.PI / 12;
      const lon = point.lon + radius * Math.cos(angle) / longitudeScale, lat = point.lat + radius * Math.sin(angle);
      if (!within(region, lon, lat)) continue;
      const district = region.admin(lon, lat);
      if (district) hits.set(district.iso, district);
    }
    if (hits.size > 0) return hits.size === 1 ? hits.values().next().value : null;
  }
  return null;
}

function inheritMask(region, old, spec) {
  const mask = Int8Array.from(old.ownerMask, (owner, cell) => region.heights[cell] >= 20 ? owner : -1);
  const queue = [];
  for (let cell = 0; cell < grid.n; cell++) if (mask[cell] !== -1) queue.push(cell);
  for (let head = 0; head < queue.length; head++) {
    const cell = queue[head];
    for (let edge = grid.starts[cell]; edge < grid.starts[cell + 1]; edge++) {
      const neighbor = grid.adj[edge];
      if (region.heights[neighbor] >= 20 && mask[neighbor] === -1) {
        mask[neighbor] = mask[cell];
        queue.push(neighbor);
      }
    }
  }
  for (let cell = 0; cell < grid.n; cell++) {
    if (region.heights[cell] < 20 || mask[cell] !== -1) continue;
    const point = region.points[cell];
    mask[cell] = mask[nearest(region.project, point.lon, point.lat, other => mask[other] !== -1)];
  }
  if (old.id === 'liberation_1946') {
    const enclave = spec.nations.findIndex(nation => nation.id === 'uk_1946');
    const mainland = spec.nations.findIndex(nation => nation.id === 'roc_1946');
    const seat = nearest(region.project, 114.16, 22.29, cell => region.heights[cell] >= 20);
    for (const [cell, owner] of mask.entries()) {
      if (owner === enclave && region.points[cell].iso !== 'HK') mask[cell] = mainland;
    }
    mask[seat] = enclave;
    retainSmallPolities(spec, region, mask, new Set([seat]));
  }
  if (old.region === 'japan_detail') {
    for (const [cell, point] of region.points.entries()) {
      if (mask[cell] >= 0 && point.iso !== 'JP') mask[cell] = -2;
    }
  }
  return mask;
}

function retainSmallPolities(spec, region, owners, capitals) {
  const minimumCells = { luxembourg: 6, east_germany: 6, korea_north: 6, korea_south: 6, uk_1946: 8 };
  const counts = spec.nations.map(() => 0);
  for (const owner of owners) if (owner >= 0) counts[owner]++;
  for (const [index, nation] of spec.nations.entries()) {
    const minimum = minimumCells[nation.id];
    if (!minimum) continue;
    while (counts[index] < minimum) {
      const chosen = nearest(region.project, nation.capLon, nation.capLat, cell => {
        const donor = owners[cell];
        if (donor < 0 || donor === index || counts[donor] <= minimum || capitals.has(cell)) return false;
        if (nation.id === 'east_germany' && region.points[cell].iso !== 'DE') return false;
        return grid.adj.subarray(grid.starts[cell], grid.starts[cell + 1]).some(other => owners[other] === index);
      });
      assert(chosen >= 0, `No contiguous land for ${nation.id}`);
      counts[owners[chosen]]--;
      owners[chosen] = index;
      counts[index]++;
    }
  }
}

function rebuild(regions) {
  const layers = new Map();
  const cities = JSON.parse(fs.readFileSync(path.join(atlas, 'cities_zh.json')));
  const result = [];
  assert.equal(legacy.cellCount, grid.n);
  assert.equal(grid.n, 19928);
  assert.equal(scenarios.size, 38);
  assert.equal(new Set(legacy.scenarios.map(entry => entry.id)).size, scenarios.size);
  for (const old of legacy.scenarios) {
    const spec = scenarios.get(old.id), region = regions.get(old.region);
    assert.equal(spec.nations.length, old.nationCount, old.id);
    assert.equal(spec.region, old.region);
    const epoch = epochs[old.id];
    const ids = spec.nations.map(nation => nation.id);
    const ownerMask = epoch ? new Int8Array(grid.n).fill(-1) : inheritMask(region, old, spec);
    if (epoch) {
      if (!layers.has(epoch)) layers.set(epoch, polygonIndex(path.join(HYDRO_SRC, `world_${epoch}.geojson`),
        props => props.NAME || props.SUBJECTO || props.PARTOF));
      const historical = layers.get(epoch);
      const assign = spec.region === 'europe' ? europeOwner : spec.region === 'world' ? worldOwner : asiaOwner;
      for (const [cell, point] of region.points.entries()) {
        if (region.heights[cell] < 20) continue;
        const territory = historical(point.lon, point.lat);
        const district = !point.iso && !point.prov && !territory ? coastalAdmin(region, point) : null;
        const id = assign(spec, district ? { ...point, ...district } : point, territory);
        ownerMask[cell] = ids.includes(id) ? ids.indexOf(id) : -2;
      }
      const capitals = new Set();
      for (const [index, nation] of spec.nations.entries()) {
        if (!within(region, nation.capLon, nation.capLat)) continue;
        const seat = nearest(region.project, nation.capLon, nation.capLat, cell => region.heights[cell] >= 20 && !capitals.has(cell));
        capitals.add(seat);
        ownerMask[seat] = index;
      }
      retainSmallPolities(spec, region, ownerMask, capitals);
      const reserves = new Set(outsideTheatre[spec.id].split(' '));
      for (const [cell, owner] of ownerMask.entries()) {
        if (owner !== -2) continue;
        const { iso, lon, lat } = region.points[cell];
        assert(reserves.has(iso), `${spec.id}: unassigned land ${cell} (${iso} ${lon},${lat})`);
      }
    }
    const counts = ids.map(() => 0);
    let wasteland = 0;
    for (const [cell, owner] of ownerMask.entries()) {
      assert.equal(owner === -1, region.heights[cell] < 20, `${spec.id}: cell ${cell}`);
      assert(owner >= -2 && owner < ids.length);
      if (owner >= 0) counts[owner]++;
      if (owner === -2) wasteland++;
    }
    assert(!counts.includes(0), `${old.id} lost ${ids.filter((_, index) => !counts[index])}`);
    if (epoch) console.log(`${spec.id} (${epoch}): ${wasteland} outside theatre; ${ids.map((id, index) => `${id}=${counts[index]}`).join(' ')}`);
    result.push({ ...old, ownerMask, popDensity: bakeDensity(spec, region, grid, cities) });
  }
  return result;
}

const regions = terrain();
const data = encodeBasemaps(regions);
assert.equal(parseLGAB(data).basemaps.size, 7);
const masks = encodeLGHS(grid.n, rebuild(regions));
assert.equal(parseLGHS(masks).scenarios.length, 38);
for (const [filename, bytes] of [[basePath, data], [scenarioPath, masks]]) {
  if (process.argv.includes('--check')) assert(fs.readFileSync(filename).equals(bytes), `Stale ${filename}`);
  else fs.writeFileSync(filename, bytes);
  console.log(`${path.basename(filename)} ${digest(bytes)}`);
}
