extends RefCounted
## Parameter names defined by TelemetryDeck. Available as [code]TelemetryDeck.Params[/code].

const DEVICE_PLATFORM := "TelemetryDeck.Device.platform"
const DEVICE_OPERATING_SYSTEM := "TelemetryDeck.Device.operatingSystem"
const DEVICE_SYSTEM_VERSION := "TelemetryDeck.Device.systemVersion"
const DEVICE_SYSTEM_MAJOR_VERSION := "TelemetryDeck.Device.systemMajorVersion"
const DEVICE_SYSTEM_MAJOR_MINOR_VERSION := "TelemetryDeck.Device.systemMajorMinorVersion"
const DEVICE_MODEL_NAME := "TelemetryDeck.Device.modelName"
const DEVICE_ARCHITECTURE := "TelemetryDeck.Device.architecture"
const DEVICE_TIME_ZONE := "TelemetryDeck.Device.timeZone"
const DEVICE_SCREEN_RESOLUTION_WIDTH := "TelemetryDeck.Device.screenResolutionWidth"
const DEVICE_SCREEN_RESOLUTION_HEIGHT := "TelemetryDeck.Device.screenResolutionHeight"
const DEVICE_SCREEN_SCALE_FACTOR := "TelemetryDeck.Device.screenScaleFactor"
const SCREENS_PRIMARY_WIDTH := "TelemetryDeck.Device.Screens.Primary.width"
const SCREENS_PRIMARY_HEIGHT := "TelemetryDeck.Device.Screens.Primary.height"
const SCREENS_PRIMARY_RESOLUTION := "TelemetryDeck.Device.Screens.Primary.resolution"
const SCREENS_ALL_COUNT := "TelemetryDeck.Device.Screens.All.count"

const RUN_CONTEXT_IS_DEBUG := "TelemetryDeck.RunContext.isDebug"
const RUN_CONTEXT_LOCALE := "TelemetryDeck.RunContext.locale"
const RUN_CONTEXT_LANGUAGE := "TelemetryDeck.RunContext.language"

const APP_INFO_VERSION := "TelemetryDeck.AppInfo.version"

const SDK_NAME := "TelemetryDeck.SDK.name"
const SDK_VERSION := "TelemetryDeck.SDK.version"
const SDK_NAME_AND_VERSION := "TelemetryDeck.SDK.nameAndVersion"
const SDK_BUILD_TYPE := "TelemetryDeck.SDK.buildType"

const USER_PREFERENCE_LANGUAGE := "TelemetryDeck.UserPreference.language"
const USER_PREFERENCE_REGION := "TelemetryDeck.UserPreference.region"
const USER_PREFERENCE_COLOR_SCHEME := "TelemetryDeck.UserPreference.colorScheme"

const CALENDAR_DAY_OF_MONTH := "TelemetryDeck.Calendar.dayOfMonth"
const CALENDAR_DAY_OF_WEEK := "TelemetryDeck.Calendar.dayOfWeek"
const CALENDAR_DAY_OF_YEAR := "TelemetryDeck.Calendar.dayOfYear"
const CALENDAR_WEEK_OF_YEAR := "TelemetryDeck.Calendar.weekOfYear"
const CALENDAR_IS_WEEKEND := "TelemetryDeck.Calendar.isWeekend"
const CALENDAR_MONTH_OF_YEAR := "TelemetryDeck.Calendar.monthOfYear"
const CALENDAR_QUARTER_OF_YEAR := "TelemetryDeck.Calendar.quarterOfYear"
const CALENDAR_HOUR_OF_DAY := "TelemetryDeck.Calendar.hourOfDay"

const RETENTION_TOTAL_SESSIONS_COUNT := "TelemetryDeck.Retention.totalSessionsCount"
const RETENTION_DISTINCT_DAYS_USED := "TelemetryDeck.Retention.distinctDaysUsed"
const RETENTION_DISTINCT_DAYS_USED_LAST_MONTH := "TelemetryDeck.Retention.distinctDaysUsedLastMonth"
const RETENTION_AVERAGE_SESSION_SECONDS := "TelemetryDeck.Retention.averageSessionSeconds"
const RETENTION_PREVIOUS_SESSION_SECONDS := "TelemetryDeck.Retention.previousSessionSeconds"

const ACQUISITION_FIRST_SESSION_DATE := "TelemetryDeck.Acquisition.firstSessionDate"
const ACQUISITION_IS_NEW_INSTALL := "TelemetryDeck.Acquisition.isNewInstall"
const ACQUISITION_CHANNEL := "TelemetryDeck.Acquisition.channel"
const ACQUISITION_LEAD_ID := "TelemetryDeck.Acquisition.leadID"

const ACTIVATION_FEATURE_NAME := "TelemetryDeck.Activation.featureName"

const REFERRAL_RECEIVERS_COUNT := "TelemetryDeck.Referral.receiversCount"
const REFERRAL_KIND := "TelemetryDeck.Referral.kind"
const REFERRAL_RATING_VALUE := "TelemetryDeck.Referral.ratingValue"
const REFERRAL_RATING_COMMENT := "TelemetryDeck.Referral.ratingComment"

const REVENUE_PAYWALL_SHOW_REASON := "TelemetryDeck.Revenue.paywallShowReason"

const PURCHASE_TYPE := "TelemetryDeck.Purchase.type"
const PURCHASE_COUNTRY_CODE := "TelemetryDeck.Purchase.countryCode"
const PURCHASE_CURRENCY_CODE := "TelemetryDeck.Purchase.currencyCode"
const PURCHASE_PRODUCT_ID := "TelemetryDeck.Purchase.productID"

const NAVIGATION_SCHEMA_VERSION := "TelemetryDeck.Navigation.schemaVersion"
const NAVIGATION_IDENTIFIER := "TelemetryDeck.Navigation.identifier"
const NAVIGATION_SOURCE_PATH := "TelemetryDeck.Navigation.sourcePath"
const NAVIGATION_DESTINATION_PATH := "TelemetryDeck.Navigation.destinationPath"

const ERROR_ID := "TelemetryDeck.Error.id"
const ERROR_CATEGORY := "TelemetryDeck.Error.category"
const ERROR_MESSAGE := "TelemetryDeck.Error.message"

const SIGNAL_DURATION_IN_SECONDS := "TelemetryDeck.Signal.durationInSeconds"
