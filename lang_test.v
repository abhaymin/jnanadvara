module main

import json2

fn slots(s string) []string {
	mut out := s.split('{')[1..].map(it.all_before('}'))
	out.sort()
	return out
}

fn test_every_language_reads_and_keeps_its_slots() {
	en := json2.decode[map[string]string]($embed_file('shared/lang/en.json').to_string())!
	for l in langs {
		mut file := l.file
		words := json2.decode[map[string]string](file.to_string())!
		for key, _ in en {
			said := words[key] or { '' }
			assert said != '', '${l.code} lacks ${key}'
			assert slots(said) == slots(key), '${l.code}: ${key}'
		}
	}
}

// Every sentence the source asks for is in the list translators work from.
fn test_every_sentence_asked_for_is_listed() {
	en := json2.decode[map[string]string]($embed_file('shared/lang/en.json').to_string())!
	for text in [$embed_file('app.v').to_string(), $embed_file('settings.v').to_string(),
		$embed_file('page.v').to_string(), $embed_file('panels.v').to_string(), $embed_file('ext.v').to_string(),
		$embed_file('vault.v').to_string(), $embed_file('field.v').to_string(), $embed_file('groups.v').to_string(),
		$embed_file('address.v').to_string(), $embed_file('managers.v').to_string()] {
		for ask in ['tr', 'fill', 'show_note', 'flat_button', 'act_button'] {
			for q in ["'", '"'] {
				for part in text.split('${ask}(${q}')[1..] {
					word := part.all_before(q)
					assert word == '' || word.contains('$') || word in en, word
				}
			}
		}
	}
}

fn test_fill_is_one_pass_and_regions_find_their_language() {
	assert fill('Added {name} to {app} {odd}', {
		'name': '{app}'
	}) == 'Added {app} to Jñānadvāra {odd}'
	assert (find_lang('zh-TW') or { Lang{} }).code == 'zh-CN'
	assert (find_lang('hi') or { Lang{} }).name == 'हिन्दी'
	assert find_lang('en') == none
}
