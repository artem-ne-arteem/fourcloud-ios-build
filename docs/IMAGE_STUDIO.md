# Fourcloud image studio

The web workspace opens the studio from its sidebar. On iOS it is available under Models → Images. The image catalog uses the production Polza key and current RUB exchange rate. It lists selected flat-price routes for Z-Image, Nano Banana 2 Preview, FLUX.2 Pro and Seedream 4.5 only while a matching verified catalog entry is available. The studio creates one image at a time and shows the FC reservation before submission.

Requests are stored separately from chat history. The wallet reserves the server-calculated cost once per job. Fourcloud uses Polza's asynchronous Media API, retrieves only the owner's results, and settles reported charges. Ambiguous results stay in reconciliation rather than silently charging the estimate. A provider URL remains available for up to seven days. [Polza Media API](https://github.com/polza-ai/docs/blob/HEAD/api-reference/media/create.mdx)

Text routing can use alternative providers for the same model if the current catalog verifies their rates within the existing caps. Qwen 3.6 Flash requests lower reasoning effort to improve latency. Availability still depends on the provider, its routing capacity and the account's FC. [Polza routing documentation](https://github.com/polza-ai/docs/blob/HEAD/gaidy/provider-selection.mdx)
