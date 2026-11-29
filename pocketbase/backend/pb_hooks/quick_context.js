const slots = ["time", "weather", "chat", "care"];
const weatherClaims = /雨|雪|晴|阴|霜|冷|热|冻|凉/;
const wenshan = {
  id: 8505006, label: "云南文山", latitude: 23.36306, longitude: 104.25047,
  timezone: "Asia/Shanghai",
};

function get(path, params) {
  const fixture = $os.getenv("TWO_WEATHER_TEST_URL");
  const base = /^http:\/\/127\.0\.0\.1:\d+$/.test(fixture)
    ? fixture : path === "forecast" ? "https://api.open-meteo.com" : "https://geocoding-api.open-meteo.com";
  const query = Object.keys(params).map(key => key + "=" + encodeURIComponent(params[key])).join("&");
  const result = $http.send({ url: base + "/v1/" + path + "?" + query, timeout: 5 });
  if (result.statusCode !== 200) throw new ApiError(502, "暂时无法查询城市或天气");
  return result.json;
}

function place(row) {
  if (!row || !Number.isInteger(row.id) || row.id <= 0 ||
      typeof row.name !== "string" || !row.name || typeof row.timezone !== "string" ||
      !Number.isFinite(row.latitude) || Math.abs(row.latitude) > 90 ||
      !Number.isFinite(row.longitude) || Math.abs(row.longitude) > 180) return null;
  const label = [...new Set([row.admin1, row.admin2, row.name, row.country].filter(Boolean))].join(" · ");
  return { id: row.id, label, latitude: row.latitude, longitude: row.longitude, timezone: row.timezone };
}

function search(term) {
  if (typeof term !== "string" || term.trim().length < 2 || term.length > 80) {
    throw new BadRequestError("请输入至少两个字的城市名");
  }
  try {
    return (get("search", { name: term.trim(), count: 8, language: "zh" }).results || []).map(place).filter(Boolean);
  } catch (_) {
    throw new ApiError(502, "城市查询失败，请稍后重试");
  }
}

function resolve(id) {
  if (id === null || id === wenshan.id) return wenshan;
  if (!Number.isInteger(id) || id <= 0) throw new BadRequestError("请先从搜索结果选择城市");
  let result;
  try {
    result = place(get("get", { id, language: "zh" }));
  } catch (_) {
    throw new ApiError(502, "城市查询失败，请稍后重试");
  }
  if (!result || result.id !== id) throw new BadRequestError("找不到该城市，请重新选择");
  return result;
}

function period(hour) {
  if (hour >= 6 && hour < 10) return "起床早餐";
  if (hour >= 11 && hour < 14) return "午饭";
  if (hour >= 17 && hour < 20) return "晚饭";
  if (hour >= 22 || hour < 2) return "睡前";
  if (hour >= 14 && hour < 17) return "下午";
  return "日常";
}

function forecast(city, now) {
  let data;
  try {
    data = get("forecast", {
      latitude: city.latitude, longitude: city.longitude, timezone: city.timezone,
      current: "temperature_2m,weather_code", forecast_days: 1,
    });
  } catch (_) {}
  const offset = Number.isFinite(data?.utc_offset_seconds)
    ? data.utc_offset_seconds : city.timezone === "Asia/Shanghai" ? 28800 : null;
  const local = offset === null ? null : new Date(now + offset * 1000).toISOString().slice(0, 16);
  const reading = data?.current;
  return {
    city: city.label, local, period: local ? period(Number(local.slice(11, 13))) : null,
    weather: Number.isFinite(reading?.temperature_2m) && Number.isInteger(reading?.weather_code)
      ? { celsius: reading.temperature_2m, code: reading.weather_code } : null,
  };
}

function candidatePools(candidates, recipient, context) {
  const times = {
    起床早餐: /早安|早起|起床|早餐|早饭|醒了/,
    午饭: /午饭|午餐|中饭|吃饭|吃了/,
    晚饭: /晚饭|晚餐|吃饭|吃了/,
    睡前: /睡|晚安|休息/,
    下午: /下午|歇会|喝茶/,
  };
  const weather = recipient.weather;
  const topic = [...context.chat.slice(-10), ...context.statuses].map(row => row.text).join("\n");
  const keywords = {
    time: times[recipient.period] || /问候|在吗|忙吗/,
    weather: weather?.code >= 51 ? /雨|雪|伞|滑/
      : weather?.celsius <= 12 ? /冷|暖|加衣|外套/
      : weather?.celsius >= 28 ? /热|水|防晒|凉/
      : /出门|路上|天气/,
    care: /想你|想.{0,3}你|想念|抱|辛苦|照顾|陪|加油|关心|休息/,
  };
  const pools = Object.fromEntries(slots.map(slot => [slot, []]));
  for (const [index, action] of candidates.entries()) {
    for (const slot of slots) {
      if (slot === "weather" && !weather && weatherClaims.test(action.label)) continue;
      const score = slot === "chat"
        ? Array.from(action.label).filter((char, i, chars) =>
          i + 1 < chars.length && /^[\u3400-\u9fff]{2}$/.test(char + chars[i + 1]) &&
          topic.includes(char + chars[i + 1])).length
        : action.label.match(keywords[slot])?.[0].length || 0;
      if (score) pools[slot].push({ index, ...action, score });
    }
  }
  for (const slot of slots) {
    pools[slot] = pools[slot].sort((a, b) => b.score - a.score)
      .slice(0, 16).map(({ index, emoji, label }) => ({ index, emoji, label }));
  }
  return pools;
}

function generatedEmoji(text) {
  return typeof text === "string" && text.length <= 16 &&
    Array.from(text).some(char => char.codePointAt(0) >= 0x1f000 || /[☀-➿]/.test(char)) &&
    Array.from(text).every(char => {
      const code = char.codePointAt(0);
      return (code >= 0x1f000 && code <= 0x1faff) ||
        (code >= 0xe0020 && code <= 0xe007f) || /[☀-➿\u200d\ufe0f]/.test(char);
    });
}

function validate(answer, pools, recipient) {
  const proposed = JSON.parse(answer.replace(/^\x60\x60\x60(?:json)?\s*|\s*\x60\x60\x60$/g, ""));
  if (!Array.isArray(proposed) || proposed.length !== slots.length) throw new Error("Missing quick slots");
  const result = slots.map(slot => {
    const matching = proposed.filter(item => item && item.slot === slot);
    if (matching.length !== 1) throw new Error("Duplicate or missing quick slot");
    const item = matching[0];
    if (Number.isInteger(item.index)) {
      const candidate = pools[slot].find(option => option.index === item.index);
      if (!candidate) throw new Error("Invalid quick candidate");
      return { emoji: candidate.emoji, label: candidate.label };
    }
    if (!generatedEmoji(item.emoji) || typeof item.label !== "string" ||
        !/^[\u3400-\u9fff]{1,5}$/.test(item.label) ||
        (slot === "weather" && !recipient.weather && weatherClaims.test(item.label))) {
      throw new Error("Invalid generated quick action");
    }
    return { emoji: item.emoji, label: item.label };
  });
  if (new Set(result.map(item => item.label)).size !== slots.length) throw new Error("Duplicate quick labels");
  return result;
}

module.exports = { wenshan, search, resolve, forecast, candidatePools, validate };
