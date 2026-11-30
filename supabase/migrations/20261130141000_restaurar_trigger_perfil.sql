DROP TRIGGER IF EXISTS al_crear_usuario ON auth.users;

CREATE TRIGGER al_crear_usuario
AFTER INSERT ON auth.users
FOR EACH ROW
EXECUTE FUNCTION public.crear_perfil();
