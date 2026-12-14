Map<String, dynamic> sampleRule([String base = 'https://rules.example.test']) =>
    {
      'api': '1',
      'type': 'anime',
      'name': '规则甲',
      'version': '1',
      'baseURL': base,
      'searchURL': '$base/search?q=@keyword',
      'searchList': "//li[contains(@class,'result')]",
      'searchName': 'normalize-space(.//a)',
      'searchResult': './/a/@href',
      'chapterRoads': "//ul[@class='road']",
      'chapterResult': './/a',
      'muliSources': true,
      'useNativePlayer': true,
      'userAgent': 'LocalTest',
      'referer': '$base/',
    };
const searchPage = '<li class="result"><a href="/detail"> 星河 </a></li>';
const detailPage =
    '<h1>星河</h1><ul class="road"><li><a href="/play">第一话</a></li></ul><ul class="road"><a href="/direct.mp4">直连</a></ul>';
