import 'dart:js_interop';

@JS('document.documentElement')
external _RootElement get _root;

extension type _RootElement(JSObject _) implements JSObject {
  external set lang(String code);
  external set dir(String direction);
}

void setDocumentLanguage(String code) {
  _root.lang = code == 'zh' ? 'zh-Hans' : code;
  _root.dir = code == 'ar' ? 'rtl' : 'ltr';
}
