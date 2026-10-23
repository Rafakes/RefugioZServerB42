FoodDrying = {}
FoodDrying.ItemTag = {}
FoodDrying.ItemTag.DRYABLE_MUSHROOM = ItemTag.register("fooddrying:dryablemushroom")
FoodDrying.ItemTag.DRYABLE_BERRIES = ItemTag.register("fooddrying:dryableberries")
FoodDrying.ItemTag.DRYABLE_FRUIT = ItemTag.register("fooddrying:dryablefruit")
FoodDrying.ItemTag.DRYABLE_VEGETABLE = ItemTag.register("fooddrying:dryablevegetable")
FoodDrying.ItemTag.DRYABLE_MEAT = ItemTag.register("fooddrying:dryablemeat")
FoodDrying.ItemTag.DRYABLE_FISH = ItemTag.register("fooddrying:dryablefish")
FoodDrying.ItemTag.SALTED_MEAT = ItemTag.register("fooddrying:saltedmeat")
FoodDrying.ItemTag.SALTED_FISH = ItemTag.register("fooddrying:saltedfish")
FoodDrying.ItemTag.DRYING_SALT = ItemTag.register("fooddrying:dryingsalt")
FoodDrying.ItemTag.DRYABLE_CROPS = ItemTag.register("fooddrying:dryablecrops")

-- These 6 were missing until 2026-08-27: any item script referencing an
-- unregistered custom tag in its Tags= field gets that entry silently
-- replaced with null instead of a real tag - broke FoodDrying_apply
-- SandboxSettings.lua's InfiniteShelfLife option (getItemsTag() found
-- nothing, since no item's tag list actually contained these).
FoodDrying.ItemTag.DRIED_FRUIT = ItemTag.register("fooddrying:driedfruit")
FoodDrying.ItemTag.DRIED_BERRIES = ItemTag.register("fooddrying:driedberries")
FoodDrying.ItemTag.DRIED_MUSHROOMS = ItemTag.register("fooddrying:driedmushrooms")
FoodDrying.ItemTag.DRIED_VEGETABLES = ItemTag.register("fooddrying:driedvegetables")
FoodDrying.ItemTag.DRIED_MEAT = ItemTag.register("fooddrying:driedmeat")
FoodDrying.ItemTag.DRIED_FISH = ItemTag.register("fooddrying:driedfish")