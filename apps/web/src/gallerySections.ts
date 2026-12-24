import groups from './component-groups.json';

export const gallerySections = Object.entries(groups).map(([label, slugs]) => ({
  label, slugs, id: 'group-' + label.toLowerCase().replace(/[^a-z]+/g, '-'),
}));
