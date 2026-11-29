const endpoint = "https://open.feedcoopapi.com/search_api/global_search";

function search(row, question) {
  const encrypted = row.getString("search_ciphertext");
  const secret = $os.getenv("TWO_AI_ENCRYPTION_KEY");
  if (!encrypted || secret.length !== 32) throw new BadRequestError("请先配置豆包搜索 API Key");
  const mock = $os.getenv("TWO_SEARCH_TEST_URL");
  try {
    const decrypted = $security.decrypt(encrypted, secret);
    const key = typeof decrypted === "string" ? decrypted : decrypted.map(code => String.fromCharCode(code)).join("");
    const response = $http.send({
      url: /^http:\/\/127\.0\.0\.1:\d+\/global_search$/.test(mock) ? mock : endpoint,
      method: "POST", timeout: 8,
      headers: { Authorization: "Bearer " + key, "Content-Type": "application/json" },
      body: JSON.stringify({
        Query: Array.from(question).slice(0, 100).join(""),
        SearchType: "web", DocCount: 5, MaxSnippetLength: 250,
      }),
    });
    const data = response.json;
    const result = data?.Result;
    if (response.statusCode !== 200 || data?.ResponseMetadata?.Error || !result || result.ErrorCode !== 0) {
      const code = result?.ErrorCode || data?.ResponseMetadata?.Error?.Code;
      if ([10403, 700901, 401, 403].includes(Number(code || response.statusCode))) {
        throw new ApiError(502, "豆包搜索鉴权失败，请检查搜索 API Key 和开通状态");
      }
      throw new ApiError(502, "豆包搜索暂不可用，请检查开通状态和额度");
    }
    return (result.Documents || []).slice(0, 5).filter(doc =>
      typeof doc.Url === "string" && /^https?:\/\/[^\s<>]+$/i.test(doc.Url) && doc.Url.length <= 1000
    ).map(doc => ({
      url: doc.Url,
      title: String(doc.Title || "").slice(0, 200),
      snippet: (doc.Snippet || []).filter(item => item.Type === "text")
        .map(item => item.Text || "").join(" ").slice(0, 1200),
    }));
  } catch (error) {
    if (error instanceof ApiError) throw error;
    throw new ApiError(502, "豆包搜索请求失败，请重试");
  }
}

module.exports = { search };
