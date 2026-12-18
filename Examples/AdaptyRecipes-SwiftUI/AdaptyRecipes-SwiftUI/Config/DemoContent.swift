//
//  DemoContent.swift
//  AdaptyRecipes-SwiftUI
//
//  Turn the demo into your product here: the name, the colors, the goals and the cards.
//  A text is either `.init(en: "...", zh: "...")` or a plain string for both languages.
//

import SwiftUI

enum DemoContent {
    static let appName: LocalizedText = .init(en: "Recipes", zh: "食谱")
    static let appEmoji = "🍳"

    /// The main color. White text must be readable on it.
    /// Put the same color into Supporting Files/Assets.xcassets/AccentColor.colorset.
    static let accentColor = Color(hex: 0x0E7C4A)
    /// The background of the offer banner. Dark text must be readable on it.
    static let offerColor = Color(hex: 0xFFD84D)

    static let itemOne: LocalizedText = .init(en: "recipe", zh: "道食谱")
    static let itemMany: LocalizedText = .init(en: "recipes", zh: "道食谱")
    static let allItemsTitle: LocalizedText = .init(en: "All recipes", zh: "全部食谱")
    static let detailsTitle: LocalizedText = .init(en: "Main ingredients", zh: "主要食材")
    static let stepsTitle: LocalizedText = .init(en: "Steps", zh: "步骤")

    static let offerTitle: LocalizedText = .init(en: "Premium, 50% off", zh: "高级版 5折")
    static let offerSubtitle: LocalizedText = .init(en: "Unlock all recipes", zh: "解锁全部食谱")

    /// The flow sends one of these ids as the `goal` argument.
    static let goals: [Goal] = [
        Goal(id: "quick", title: .init(en: "Cook fast", zh: "快手做饭")),
        Goal(id: "healthy", title: .init(en: "Eat healthier", zh: "吃得更健康")),
        Goal(id: "family", title: .init(en: "Feed the family", zh: "为全家做饭")),
    ]

    /// Keep at least one free card of 10 minutes or less for each goal: the shortest time on the picker is 10.
    /// The other rules are in AGENTS.md, step 2. DemoContentTests checks them.
    static let items: [DemoItem] = [
        DemoItem(
            id: "egg_drop_soup", emoji: "🥣", title: .init(en: "Egg drop soup", zh: "蛋花汤"),
            minutes: 10, goalId: "quick",
            details: [.init(en: "2 eggs", zh: "鸡蛋 2 个"), .init(en: "500 ml stock", zh: "高汤 500 毫升"), .init(en: "Spring onion", zh: "小葱")],
            steps: [
                .init(en: "Bring the stock to a boil.", zh: "高汤煮沸。"),
                .init(en: "Pour in the beaten eggs while stirring.", zh: "边搅拌边倒入蛋液。"),
                .init(en: "Top with spring onion.", zh: "撒上葱花。"),
            ]
        ),
        DemoItem(
            id: "tomato_eggs", emoji: "🍳", title: .init(en: "Tomato and egg stir-fry", zh: "番茄炒蛋"),
            minutes: 10, goalId: "quick",
            details: [.init(en: "3 eggs", zh: "鸡蛋 3 个"), .init(en: "2 tomatoes", zh: "番茄 2 个"), .init(en: "A pinch of sugar", zh: "糖少许")],
            steps: [
                .init(en: "Scramble the eggs and set them aside.", zh: "鸡蛋炒熟盛出。"),
                .init(en: "Fry the tomatoes until soft.", zh: "番茄炒软出汁。"),
                .init(en: "Return the eggs and season.", zh: "倒回鸡蛋，调味翻匀。"),
            ]
        ),
        DemoItem(
            id: "sesame_noodles", emoji: "🍜", title: .init(en: "Cold sesame noodles", zh: "麻酱凉面"),
            minutes: 15, goalId: "quick",
            details: [.init(en: "200 g noodles", zh: "面条 200 克"), .init(en: "3 tbsp sesame paste", zh: "芝麻酱 3 汤匙"), .init(en: "1 cucumber", zh: "黄瓜 1 根")],
            steps: [
                .init(en: "Boil the noodles and rinse them in cold water.", zh: "面条煮熟过凉水。"),
                .init(en: "Thin the sesame paste with soy sauce.", zh: "用酱油调开芝麻酱。"),
                .init(en: "Toss with sliced cucumber.", zh: "加黄瓜丝拌匀。"),
            ]
        ),
        DemoItem(
            id: "shrimp_rice", emoji: "🍤", title: .init(en: "Shrimp fried rice", zh: "虾仁炒饭"),
            minutes: 15, goalId: "quick",
            details: [.init(en: "300 g cooked rice", zh: "米饭 300 克"), .init(en: "150 g shrimp", zh: "虾仁 150 克"), .init(en: "1 egg", zh: "鸡蛋 1 个")],
            steps: [
                .init(en: "Fry the shrimp for two minutes.", zh: "虾仁炒 2 分钟。"),
                .init(en: "Add the egg and the rice.", zh: "加入鸡蛋和米饭。"),
                .init(en: "Stir over high heat and season.", zh: "大火翻炒调味。"),
            ]
        ),
        DemoItem(
            id: "avocado_toast", emoji: "🥑", title: .init(en: "Avocado toast", zh: "牛油果吐司"),
            minutes: 10, goalId: "quick",
            details: [.init(en: "2 slices of bread", zh: "面包 2 片"), .init(en: "1 avocado", zh: "牛油果 1 个"), .init(en: "Lemon juice", zh: "柠檬汁")],
            steps: [
                .init(en: "Toast the bread.", zh: "面包烤脆。"),
                .init(en: "Mash the avocado with lemon juice.", zh: "牛油果加柠檬汁压成泥。"),
                .init(en: "Spread and season.", zh: "抹在面包上，调味。"),
            ]
        ),
        DemoItem(
            id: "beef_wrap", emoji: "🌯", title: .init(en: "Beef wrap", zh: "牛肉卷饼"),
            minutes: 20, goalId: "quick",
            details: [.init(en: "200 g beef", zh: "牛肉 200 克"), .init(en: "2 tortillas", zh: "薄饼 2 张"), .init(en: "Lettuce", zh: "生菜")],
            steps: [
                .init(en: "Slice and sear the beef.", zh: "牛肉切片煎香。"),
                .init(en: "Warm the tortillas.", zh: "薄饼加热。"),
                .init(en: "Fill and roll.", zh: "放入馅料卷起。"),
            ]
        ),
        DemoItem(
            id: "mapo_tofu", emoji: "🌶️", title: .init(en: "Mapo tofu", zh: "麻婆豆腐"),
            minutes: 20, goalId: "quick", isPremium: true,
            details: [.init(en: "400 g tofu", zh: "豆腐 400 克"), .init(en: "100 g minced beef", zh: "牛肉末 100 克"), .init(en: "1 tbsp chili bean paste", zh: "豆瓣酱 1 汤匙")],
            steps: [
                .init(en: "Fry the beef with the bean paste.", zh: "牛肉末和豆瓣酱炒香。"),
                .init(en: "Add the tofu and stock, simmer.", zh: "加豆腐和高汤小火煮。"),
                .init(en: "Thicken and add Sichuan pepper.", zh: "勾芡，撒花椒粉。"),
            ]
        ),
        DemoItem(
            id: "pan_pizza", emoji: "🍕", title: .init(en: "Pan pizza", zh: "平底锅披萨"),
            minutes: 25, goalId: "quick", isPremium: true,
            details: [.init(en: "1 pizza base", zh: "披萨饼底 1 张"), .init(en: "Pizza sauce", zh: "披萨酱"), .init(en: "Mozzarella", zh: "马苏里拉奶酪")],
            steps: [
                .init(en: "Heat the base in a pan.", zh: "饼底放平底锅加热。"),
                .init(en: "Add the sauce and cheese.", zh: "抹酱并铺上奶酪。"),
                .init(en: "Cover until the cheese melts.", zh: "盖上锅盖至奶酪融化。"),
            ]
        ),
        DemoItem(
            id: "greek_salad", emoji: "🥗", title: .init(en: "Greek salad", zh: "希腊沙拉"),
            minutes: 10, goalId: "healthy",
            details: [.init(en: "2 tomatoes", zh: "番茄 2 个"), .init(en: "1 cucumber", zh: "黄瓜 1 根"), .init(en: "100 g feta", zh: "菲达奶酪 100 克")],
            steps: [
                .init(en: "Chop the vegetables.", zh: "蔬菜切块。"),
                .init(en: "Add the feta and olives.", zh: "加入奶酪和橄榄。"),
                .init(en: "Dress with olive oil.", zh: "淋上橄榄油。"),
            ]
        ),
        DemoItem(
            id: "yogurt_bowl", emoji: "🫐", title: .init(en: "Yogurt and berry bowl", zh: "莓果酸奶碗"),
            minutes: 10, goalId: "healthy",
            details: [.init(en: "200 g yogurt", zh: "酸奶 200 克"), .init(en: "A handful of berries", zh: "莓果一把"), .init(en: "Nuts", zh: "坚果")],
            steps: [
                .init(en: "Spoon the yogurt into a bowl.", zh: "酸奶倒入碗中。"),
                .init(en: "Add the berries and nuts.", zh: "加入莓果和坚果。"),
                .init(en: "Finish with a little honey.", zh: "淋少许蜂蜜。"),
            ]
        ),
        DemoItem(
            id: "garlic_broccoli", emoji: "🥦", title: .init(en: "Garlic broccoli", zh: "蒜蓉西兰花"),
            minutes: 15, goalId: "healthy",
            details: [.init(en: "1 head of broccoli", zh: "西兰花 1 棵"), .init(en: "4 cloves of garlic", zh: "蒜 4 瓣"), .init(en: "Light soy sauce", zh: "生抽")],
            steps: [
                .init(en: "Blanch the broccoli for two minutes.", zh: "西兰花焯水 2 分钟。"),
                .init(en: "Fry the garlic until golden.", zh: "蒜末炒至金黄。"),
                .init(en: "Toss together with soy sauce.", zh: "加生抽一起翻匀。"),
            ]
        ),
        DemoItem(
            id: "steamed_fish", emoji: "🐟", title: .init(en: "Steamed fish with ginger", zh: "姜丝蒸鱼"),
            minutes: 25, goalId: "healthy",
            details: [.init(en: "1 sea bass", zh: "鲈鱼 1 条"), .init(en: "Ginger", zh: "姜"), .init(en: "Soy sauce", zh: "蒸鱼豉油")],
            steps: [
                .init(en: "Lay the ginger over the fish.", zh: "鱼身铺上姜丝。"),
                .init(en: "Steam for ten minutes.", zh: "蒸 10 分钟。"),
                .init(en: "Pour over the soy sauce, then hot oil.", zh: "淋上豉油，再浇热油。"),
            ]
        ),
        DemoItem(
            id: "chicken_salad", emoji: "🥬", title: .init(en: "Chicken and quinoa salad", zh: "鸡肉藜麦沙拉"),
            minutes: 30, goalId: "healthy",
            details: [.init(en: "1 chicken breast", zh: "鸡胸肉 1 块"), .init(en: "100 g quinoa", zh: "藜麦 100 克"), .init(en: "Mixed leaves", zh: "混合沙拉菜")],
            steps: [
                .init(en: "Cook the quinoa.", zh: "藜麦煮熟。"),
                .init(en: "Sear and slice the chicken.", zh: "鸡胸肉煎熟切片。"),
                .init(en: "Mix with the leaves and dress.", zh: "加入沙拉菜，淋上酱汁拌匀。"),
            ]
        ),
        DemoItem(
            id: "carrot_soup", emoji: "🥕", title: .init(en: "Carrot and ginger soup", zh: "姜香胡萝卜浓汤"),
            minutes: 35, goalId: "healthy",
            details: [.init(en: "500 g carrots", zh: "胡萝卜 500 克"), .init(en: "Ginger", zh: "姜"), .init(en: "Vegetable stock", zh: "蔬菜高汤")],
            steps: [
                .init(en: "Soften the carrots with ginger.", zh: "胡萝卜和姜炒软。"),
                .init(en: "Simmer in stock for 20 minutes.", zh: "加高汤煮 20 分钟。"),
                .init(en: "Blend until smooth.", zh: "用料理机打至顺滑。"),
            ]
        ),
        DemoItem(
            id: "salmon_bowl", emoji: "🍣", title: .init(en: "Salmon rice bowl", zh: "三文鱼盖饭"),
            minutes: 20, goalId: "healthy", isPremium: true,
            details: [.init(en: "200 g salmon", zh: "三文鱼 200 克"), .init(en: "Brown rice", zh: "糙米饭"), .init(en: "Edamame", zh: "毛豆")],
            steps: [
                .init(en: "Sear the salmon.", zh: "三文鱼煎香。"),
                .init(en: "Fill a bowl with rice and edamame.", zh: "碗中盛入米饭，放上毛豆。"),
                .init(en: "Add the salmon and sesame.", zh: "放上三文鱼，撒芝麻。"),
            ]
        ),
        DemoItem(
            id: "stuffed_peppers", emoji: "🫑", title: .init(en: "Stuffed peppers", zh: "酿甜椒"),
            minutes: 40, goalId: "healthy", isPremium: true,
            details: [.init(en: "4 peppers", zh: "甜椒 4 个"), .init(en: "200 g turkey", zh: "火鸡肉 200 克"), .init(en: "Rice", zh: "米饭")],
            steps: [
                .init(en: "Halve the peppers.", zh: "甜椒对半切开。"),
                .init(en: "Fill with turkey and rice.", zh: "填入火鸡肉和米饭。"),
                .init(en: "Bake for 25 minutes.", zh: "烤 25 分钟。"),
            ]
        ),
        DemoItem(
            id: "pancakes", emoji: "🥞", title: .init(en: "Family pancakes", zh: "家常松饼"),
            minutes: 10, goalId: "family",
            details: [.init(en: "200 g flour", zh: "面粉 200 克"), .init(en: "2 eggs", zh: "鸡蛋 2 个"), .init(en: "300 ml milk", zh: "牛奶 300 毫升")],
            steps: [
                .init(en: "Whisk everything into a batter.", zh: "全部搅成面糊。"),
                .init(en: "Fry small rounds.", zh: "煎成小圆饼。"),
                .init(en: "Serve with fruit.", zh: "配水果食用。"),
            ]
        ),
        DemoItem(
            id: "corn_soup", emoji: "🌽", title: .init(en: "Creamy corn soup", zh: "奶油玉米浓汤"),
            minutes: 10, goalId: "family",
            details: [.init(en: "2 cobs of corn", zh: "玉米 2 根"), .init(en: "300 ml milk", zh: "牛奶 300 毫升"), .init(en: "Butter", zh: "黄油")],
            steps: [
                .init(en: "Cut the kernels off the cobs.", zh: "切下玉米粒。"),
                .init(en: "Simmer with milk and butter.", zh: "加牛奶和黄油小火煮。"),
                .init(en: "Blend half and stir it back in.", zh: "取一半打成糊，再倒回锅中。"),
            ]
        ),
        DemoItem(
            id: "spaghetti", emoji: "🍝", title: .init(en: "Spaghetti with meat sauce", zh: "肉酱意面"),
            minutes: 30, goalId: "family",
            details: [.init(en: "400 g spaghetti", zh: "意面 400 克"), .init(en: "300 g minced beef", zh: "牛肉末 300 克"), .init(en: "Tomato sauce", zh: "番茄酱汁")],
            steps: [
                .init(en: "Brown the beef.", zh: "牛肉末炒香。"),
                .init(en: "Add the sauce and simmer.", zh: "加番茄酱汁小火煮。"),
                .init(en: "Serve over the spaghetti.", zh: "浇在意面上。"),
            ]
        ),
        DemoItem(
            id: "chicken_wings", emoji: "🍗", title: .init(en: "Cola chicken wings", zh: "可乐鸡翅"),
            minutes: 35, goalId: "family",
            details: [.init(en: "10 chicken wings", zh: "鸡翅中 10 个"), .init(en: "330 ml cola", zh: "可乐 330 毫升"), .init(en: "Soy sauce", zh: "酱油")],
            steps: [
                .init(en: "Brown the wings on both sides.", zh: "鸡翅两面煎黄。"),
                .init(en: "Add the cola and soy sauce.", zh: "倒入可乐和酱油。"),
                .init(en: "Simmer until the sauce is thick.", zh: "煮至收汁。"),
            ]
        ),
        DemoItem(
            id: "curry", emoji: "🍛", title: .init(en: "Mild chicken curry", zh: "微辣咖喱鸡"),
            minutes: 40, goalId: "family",
            details: [.init(en: "500 g chicken", zh: "鸡肉 500 克"), .init(en: "2 potatoes", zh: "土豆 2 个"), .init(en: "Curry roux", zh: "咖喱块")],
            steps: [
                .init(en: "Brown the chicken and potatoes.", zh: "鸡肉和土豆炒香。"),
                .init(en: "Cover with water and simmer.", zh: "加水炖煮。"),
                .init(en: "Stir in the roux.", zh: "放入咖喱块搅匀。"),
            ]
        ),
        DemoItem(
            id: "braised_pork", emoji: "🍲", title: .init(en: "Red-braised pork", zh: "红烧肉"),
            minutes: 60, goalId: "family",
            details: [.init(en: "600 g pork belly", zh: "五花肉 600 克"), .init(en: "Rock sugar", zh: "冰糖"), .init(en: "Soy sauce", zh: "酱油")],
            steps: [
                .init(en: "Blanch and cut the pork.", zh: "五花肉焯水切块。"),
                .init(en: "Caramelize the sugar and coat the pork.", zh: "炒糖色，裹匀肉块。"),
                .init(en: "Braise for 45 minutes.", zh: "小火炖 45 分钟。"),
            ]
        ),
        DemoItem(
            id: "dumplings", emoji: "🥟", title: .init(en: "Pork dumplings", zh: "猪肉饺子"),
            minutes: 50, goalId: "family", isPremium: true,
            details: [.init(en: "40 wrappers", zh: "饺子皮 40 张"), .init(en: "400 g minced pork", zh: "猪肉末 400 克"), .init(en: "Cabbage", zh: "白菜")],
            steps: [
                .init(en: "Mix the filling.", zh: "调好馅料。"),
                .init(en: "Fill and seal the wrappers.", zh: "包好饺子。"),
                .init(en: "Boil until they float.", zh: "煮至浮起。"),
            ]
        ),
        DemoItem(
            id: "cake", emoji: "🍰", title: .init(en: "Strawberry sponge cake", zh: "草莓海绵蛋糕"),
            minutes: 60, goalId: "family", isPremium: true,
            details: [.init(en: "4 eggs", zh: "鸡蛋 4 个"), .init(en: "120 g flour", zh: "面粉 120 克"), .init(en: "Strawberries and cream", zh: "草莓和奶油")],
            steps: [
                .init(en: "Whip the eggs with sugar.", zh: "鸡蛋加糖打发。"),
                .init(en: "Fold in the flour and bake.", zh: "筛入面粉，翻拌均匀后烘烤。"),
                .init(en: "Fill with cream and strawberries.", zh: "夹入奶油和草莓。"),
            ]
        ),
    ]
}
