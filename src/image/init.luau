--!strict

local Codec = require "./image/codec"
local Deliver = require "./image/deliver"
local Measure = require "./image/measure"
local Png = require "./image/png"
local Provider = require "./image/provider"
local Metrics = require "./image/qa-metrics"
local Review = require "./image/review"
local Sheet = require "./image/sheet"

export type Codec = Codec.Codec
export type Digest = Codec.Digest
export type Decoded = Codec.Decoded
export type Image = Codec.Image
export type Rgba = Codec.Rgba
export type DeliverConfig = Deliver.Config
export type DeliverFacts = Deliver.Facts
export type DeliverResult = Deliver.Result
export type DeliverSuccess = Deliver.Success
export type MeasureBounds = Measure.Bounds
export type MeasureConfig = Measure.Config
export type MeasureOutcome = Measure.Outcome
export type MeasureEvidence = Measure.Evidence
export type Measurement = Measure.Measurement
export type MetricThresholds = Metrics.Thresholds
export type MetricHueBand = Metrics.HueBand
export type ProviderConfig = Provider.Config
export type ProviderFailure = Provider.Failure
export type ProviderInput = Provider.Input
export type ProviderInputRecord = Provider.InputRecord
export type ProviderJob = Provider.Job
export type ProviderParameters = Provider.Parameters
export type ProviderReply = Provider.Reply
export type ProviderRequest = Provider.Request
export type ProviderResult = Provider.Result
export type ProviderSuccess = Provider.Success
export type ReviewConfig = Review.Config
export type ReviewOutcome = Review.Outcome
export type ReviewRequest = Review.Request
export type SheetConfig = Sheet.Config
export type SheetPanel = Sheet.Panel
export type SheetPlacement = Sheet.Placement
export type SheetResult = Sheet.Result
export type SheetSuccess = Sheet.Success

return {
	codec = Codec,
	png = { decode = Png.decode, encodeRgba = Png.encodeRgba, sample = Png.sample },
	deliver = { run = Deliver.run },
	measure = {
		MEDIA_TYPE = Measure.MEDIA_TYPE,
		pngDimensions = Measure.pngDimensions,
		measure = Measure.measure,
		artifact = Measure.artifact,
		runStage = Measure.runStage,
	},
	metrics = Metrics,
	provider = { MEDIA_TYPE = Provider.MEDIA_TYPE, run = Provider.run },
	review = { DEFAULT_CONFIG = Review.DEFAULT_CONFIG, stage = Review.stage, runStage = Review.runStage },
	sheet = Sheet.sheet,
}
