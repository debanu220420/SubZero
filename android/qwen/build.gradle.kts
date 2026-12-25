plugins { id("com.android.asset-pack") }
assetPack {
    packName.set("qwen")
    dynamicDelivery { deliveryType.set("install-time") }
}
