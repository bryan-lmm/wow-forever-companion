-- MarketData.lua: daily average prices for the Market, Herbs and crafting pages. Empty in the download.
-- Fill it on your own computer with your own auction house: node tools/gen_marketdata.js --house <number> (see README).
-- The data then comes from Umbral Market, https://umbralmarket.com/forever, for your personal use: do not publish the filled file.
-- Without it the addon still works; prices then come from your own auction house visits and from Auctionator.
ClaudeCompanionMarketData = { v = 2, ts = 0, days = {}, items = {}, herbs = {}, recipes = {} }
