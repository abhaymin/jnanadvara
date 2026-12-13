// The words on screen, in the reader's language (../antarjala/src/lang.rs, the same files). The
// English text is the key, so a word with no translation is shown in English.
module main

import json2
import v.embed_file

struct Lang {
	code string
	name string // in its own script
	file embed_file.EmbedFileData
}

const langs = [
	Lang{'hi', 'हिन्दी', $embed_file('shared/lang/hi.json', .zlib)},
	Lang{'bn', 'বাংলা', $embed_file('shared/lang/bn.json', .zlib)},
	Lang{'mr', 'मराठी', $embed_file('shared/lang/mr.json', .zlib)},
	Lang{'te', 'తెలుగు', $embed_file('shared/lang/te.json', .zlib)},
	Lang{'ta', 'தமிழ்', $embed_file('shared/lang/ta.json', .zlib)},
	Lang{'gu', 'ગુજરાતી', $embed_file('shared/lang/gu.json', .zlib)},
	Lang{'kn', 'ಕನ್ನಡ', $embed_file('shared/lang/kn.json', .zlib)},
	Lang{'ml', 'മലയാളം', $embed_file('shared/lang/ml.json', .zlib)},
	Lang{'pa', 'ਪੰਜਾਬੀ', $embed_file('shared/lang/pa.json', .zlib)},
	Lang{'or', 'ଓଡ଼ିଆ', $embed_file('shared/lang/or.json', .zlib)},
	Lang{'as', 'অসমীয়া', $embed_file('shared/lang/as.json', .zlib)},
	Lang{'ur', 'اردو', $embed_file('shared/lang/ur.json', .zlib)},
	Lang{'es', 'Español', $embed_file('shared/lang/es.json', .zlib)},
	Lang{'fr', 'Français', $embed_file('shared/lang/fr.json', .zlib)},
	Lang{'de', 'Deutsch', $embed_file('shared/lang/de.json', .zlib)},
	Lang{'it', 'Italiano', $embed_file('shared/lang/it.json', .zlib)},
	Lang{'pt', 'Português', $embed_file('shared/lang/pt.json', .zlib)},
	Lang{'ru', 'Русский', $embed_file('shared/lang/ru.json', .zlib)},
	Lang{'tr', 'Türkçe', $embed_file('shared/lang/tr.json', .zlib)},
	Lang{'ar', 'العربية', $embed_file('shared/lang/ar.json', .zlib)},
	Lang{'id', 'Bahasa Indonesia', $embed_file('shared/lang/id.json', .zlib)},
	Lang{'ja', '日本語', $embed_file('shared/lang/ja.json', .zlib)},
	Lang{'ko', '한국어', $embed_file('shared/lang/ko.json', .zlib)},
	Lang{'zh-CN', '简体中文', $embed_file('shared/lang/zh-CN.json', .zlib)},
]

// The words in use, and the widgets made once whose words change with the language.
@[heap]
struct Spoken {
mut:
	code  string
	words map[string]string
	shown []Said
}

struct Said {
	widget voidptr
	prop   string
	text   string
}

const spoken = &Spoken{}

// The catalogue for a code: its own, or its language's when only the region differs.
fn find_lang(code string) ?Lang {
	for l in langs {
		if l.code == code {
			return l
		}
	}
	for l in langs {
		if l.code.all_before('-') == code.all_before('-') {
			return l
		}
	}
	return none
}

fn lang_name(code string) string {
	l := find_lang(code) or { return 'English' }
	return l.name
}

// The desktop's language, as GTK reads it (LANGUAGE, LC_ALL, LC_MESSAGES, LANG, in their order).
fn system_lang() string {
	return desktop_lang(vstr(unsafe { C.g_get_language_names()[0] }))
}

// Speaks `setting`, or the desktop's language when it is empty. Whether that is a change.
fn speak(setting string) bool {
	mut s := unsafe { spoken }
	l := find_lang(if setting == '' { system_lang() } else { setting }) or { Lang{} }
	if l.code == s.code {
		return false
	}
	s.code = l.code
	mut file := l.file
	s.words = if l.code == '' {
		map[string]string{}
	} else {
		json2.decode[map[string]string](file.to_string()) or { map[string]string{} }
	}
	// Arabic and Urdu read from the right, and GTK mirrors the window with them.
	C.gtk_widget_set_default_direction(if right_to_left() {
		C.GTK_TEXT_DIR_RTL
	} else {
		C.GTK_TEXT_DIR_LTR
	})
	for w in s.shown {
		C.g_object_set(w.widget, cs(w.prop), cs(tr(w.text)), unsafe { nil })
	}
	return true
}

// Fonts to name after the Latin one. Left to itself Pango takes some Arabic letters from
// "Noto Sans Math", which do not join, and draws Chinese and Korean in Japanese shapes.
fn script_fonts() string {
	han := match spoken.code {
		'zh-CN' { 'SC' }
		'ko' { 'KR' }
		else { 'JP' }
	}
	return '"Noto Sans Arabic", "Noto Sans CJK ${han}", Cantarell,'
}

fn right_to_left() bool {
	return spoken.code in ['ar', 'ur']
}

// A label in the language in use.
fn tr(en string) string {
	return spoken.words[en] or { en }
}

// A sentence with {names} in it. `{app}` is always the browser. One pass: a value is never itself filled.
fn fill(en string, with map[string]string) string {
	mut out := ''
	mut rest := tr(en)
	for {
		i := rest.index('{') or { break }
		out += rest[..i]
		rest = rest[i + 1..]
		e := rest.index('}') or { -1 }
		key := if e >= 0 { rest[..e] } else { '' }
		if key == 'app' {
			out += 'Jñānadvāra'
		} else if v := with[key] {
			out += v
		} else {
			out += '{'
			continue
		}
		rest = rest[e + 1..]
	}
	return out + rest
}

// Gives a widget made once its words (`prop`: label, tooltip-text, placeholder-text), now and
// whenever the language changes.
fn says(w voidptr, prop string, en string) {
	C.g_object_set(w, cs(prop), cs(tr(en)), unsafe { nil })
	mut s := unsafe { spoken }
	s.shown << Said{w, prop, en}
}
